#include "world_gen.h"
#include "world_rivers.h"
#include "world_terrain.h"

#include "../util/noise.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>
#include <unordered_map>
#include <functional>
#include <mutex>
#include <queue>

using namespace godot;
using namespace fnoise;

namespace {

inline int64_t ifloor(double v) { return (int64_t)std::floor(v); }

struct Vec2d {
	double x, z;
};

} // namespace

WorldGen::WorldGen() {
	new_land();
}
WorldGen::~WorldGen() {}

void WorldGen::new_land() {
	old_land = std::move(land);
	land = std::make_unique<Land>(seed, hilliness);
}

void WorldGen::set_seed(int64_t p_seed) {
	seed = (uint64_t)p_seed * 0x9e3779b97f4a7c15ULL + 0x1234567ULL;
	new_land();
	clear_cache();
}

void WorldGen::set_hilliness(double v) {
	hilliness = v;
	new_land();
	clear_cache();
}

void WorldGen::set_road_twist(double v) {
	road_twist = v;
	clear_cache();
}

void WorldGen::clear_cache() {
	std::unique_lock<QuickLock> lock(mtx);
	cells.clear();
	buckets.clear();
	node_buckets.clear();
	site_buckets.clear();
	settled.clear();
	place_buckets.clear();
	lot_buckets.clear();
	std::unique_lock<QuickLock> steps(steps_mtx);
	node_cache.clear();
	for (auto &one : raw_cache) {
		one.clear();
	}
	for (auto &one : plain_cache) {
		one.clear();
	}
	for (auto &one : eased_cache) {
		one.clear();
	}
	place_cache.clear();
	route_cache.clear();
	toil_cache.clear();
	for (auto &one : built_cache) {
		one.clear();
	}
	hub_cache.clear();
	first_hubs.clear();
	motorway_cache.clear();
	laid_cache.clear();
	motorway_plans.clear();
	rail_known.clear();
	stop_cache.clear();
	rail_cache.clear();
	course_cache.clear();
	way_cache.clear();
	calls_cache.clear();
}

int64_t WorldGen::get_cached_cell_count() const {
	std::shared_lock<QuickLock> lock(mtx);
	return (int64_t)cells.size();
}

// ---------------------------------------------------------------------------
// Road network
// ---------------------------------------------------------------------------

WorldGen::NodeInfo WorldGen::node_at(int64_t ci, int64_t cj) const {
	NodeInfo n;
	n.ci = ci;
	n.cj = cj;
	// Many more cells are asked about than are ever driven through (for the map, or to find a
	// start), so this goes by the quick look at the land. seat_node() gives the exact height.
	auto look = [&](double x, double z, double &gap, bool &lake) {
		Fields f;
		double level;
		const double h = land->survey(x, z, f, gap, level);
		lake = level > h - 3.0;
		return h;
	};
	// The steepest way off a place, and whether there is a lake on any side of it.
	auto slope_at = [&](double x, double z, double h, bool &wet) {
		double steepest = 0.0;
		wet = false;
		for (int d = 0; d < 4; d++) {
			double gap;
			bool lake;
			steepest = std::max(steepest, std::fabs(look(x + (d - 1) % 2 * 90.0, z + (d - 2) % 2 * 90.0, gap, lake) - h) / 90.0);
			wet = wet || lake;
		}
		return steepest;
	};
	// The first six tries want a good distance to the nearest river, the rest make do with less.
	// Among mountains the lowest of them all is taken: junctions and villages lie in the valleys.
	int best = -1;
	double low = 1e9;
	for (int q = 0; q < 12; q++) {
		const int k = q % 6;
		const double px = ((double)ci + 0.2 + 0.6 * hash01(seed, ci, cj, 100 + k * 2)) * CELL;
		const double pz = ((double)cj + 0.2 + 0.6 * hash01(seed, ci, cj, 101 + k * 2)) * CELL;
		double dry;
		bool lake, wet;
		const double h = look(px, pz, dry, lake);
		if (h < 4.5 || h > 1150.0 || h >= low || lake || dry < (q < 6 ? 300.0 : 200.0)) {
			continue;
		}
		const double slope = slope_at(px, pz, h, wet);
		if (wet || (slope > 0.16 && (q < 11 || best >= 0))) {
			continue; // on a hillside, or on the brink of a lake
		}
		Fields f;
		double gap, level;
		land->survey(px, pz, f, gap, level);
		if (f.mount < 0.08) {
			best = k;
			break;
		}
		// A road runs straight out of a junction: better a valley floor with room for that than a ledge.
		// And the land has to fall away gently enough to drive down on it, on three sides at least: nobody
		// builds a junction on top of a cliff, where every road to it would stand on stilts.
		double rise = 0.0;
		int ways = 0;
		for (int d = 0; d < 8; d++) {
			bool gentle = true;
			for (double out : { 330.0, 750.0, 1250.0 }) {
				const double there = look(px + std::cos(d * 0.7853982) * out, pz + std::sin(d * 0.7853982) * out, gap, wet);
				rise += out < 400.0 ? std::fabs(there - h) / (8.0 * 330.0) : 0.0;
				gentle = gentle && std::max(there, 0.0) > h - 0.085 * out - 18.0;
			}
			ways += gentle;
		}
		if (ways < 3) {
			continue;
		}
		const double worth = h + 1500.0 * std::max(0.0, rise - 0.08) + 40.0 * (8 - ways);
		if (worth < low) {
			best = k;
			low = worth;
		}
	}
	if (best >= 0) {
		const double px = ((double)ci + 0.2 + 0.6 * hash01(seed, ci, cj, 100 + best * 2)) * CELL;
		const double pz = ((double)cj + 0.2 + 0.6 * hash01(seed, ci, cj, 101 + best * 2)) * CELL;
		double dry, gap;
		bool lake, wet;
		double h = look(px, pz, dry, lake);
		const double slope = slope_at(px, pz, h, wet);
		n.exists = true;
		n.x = px;
		n.z = pz;
		n.y = (float)std::max(h, 3.0);
		Fields f;
		land->survey(px, pz, f, gap, h);
		h = n.y;
		double r = hash01(seed, ci, cj, 7);
		bool flat = slope < 0.07 && f.mount < 0.2;
		// Some stretches of country are thickly settled, others are left almost empty.
		n.pop = clamp01(0.5 + 0.75 * perlin(seed + 41, px / 21000.0, pz / 21000.0) + 0.25 * perlin(seed + 42, px / 8000.0, pz / 8000.0)) * (1.0 - 0.8 * f.desert) * (1.0 - 0.75 * clamp01(f.mount * 1.6));
		double city = 0.05 + 0.2 * n.pop, town = city + 0.1 + 0.2 * n.pop, village = town + 0.22 + 0.2 * n.pop;
		// A town of any size is laid out on level, dry ground: how many of the places round it are that?
		auto level_round = [&](double reach, double steep) {
			int good = 0;
			for (int d = 0; d < 8; d++) {
				double water;
				bool pool;
				const double there = look(px + std::cos(d * 0.7853982) * reach, pz + std::sin(d * 0.7853982) * reach, water, pool);
				good += there > 2.5 && std::fabs(there - h) < reach * steep && !pool && water > 60.0;
			}
			return good;
		};
		if (r < city && flat && f.desert < 0.5 && dry > 430.0 && level_round(420.0, 0.06) == 8 && level_round(780.0, 0.05) >= 7) {
			n.type = 3;
		} else if (r < town && flat && dry > 240.0 && level_round(300.0, 0.08) >= 7) {
			n.type = 2;
		} else if (r < village && dry > 150.0) {
			n.type = 1;
		} else if (r > 0.88) {
			n.type = 4;
		} else {
			n.type = 0;
		}
		n.turn = (hash01(seed, ci, cj, 9) - 0.5) * 0.7;
		n.radius = n.type == 3 ? 16.0f : (n.type == 2 ? 14.0f : 12.0f);
	}
	return n;
}

// A junction sits level in its surroundings, so its height is an average.
void WorldGen::seat_node(NodeInfo &n) const {
	if (n.exists) {
		const double sum = base_height(n.x, n.z) + base_height(n.x + 40.0, n.z) + base_height(n.x, n.z + 40.0) + base_height(n.x - 40.0, n.z) + base_height(n.x, n.z - 40.0);
		n.y = (float)std::max(sum / 5.0, 3.0);
	}
}

// How hard the land is on a road from one junction to the next: how far, on the average, it would have to
// stand above the land to climb to the higher of its two ends evenly, in metres, along the best of three ways.
double WorldGen::edge_toil(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const {
	const uint64_t k = hash_combine(seed, ci, cj, 260 + dir);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = toil_cache.find(k);
		if (it != toil_cache.end()) {
			return it->second;
		}
	}
	const double dx = b.x - a.x, dz = b.z - a.z, gap = std::hypot(dx, dz) + 1e-9;
	const int n = std::max(4, (int)(gap / 110.0));
	double best = 1e9;
	std::vector<double> h((size_t)n + 1);
	for (double bow : { 0.0, 450.0, -450.0 }) {
		const double most = 0.085 * (bow == 0.0 ? 1.05 : 1.12) * gap / n;
		for (int i = 0; i <= n; i++) {
			const double t = (double)i / n, side = bow * std::sin(t * 3.14159265358979);
			Fields f;
			double river, level;
			h[i] = i == 0 ? a.y : (i == n ? b.y : land->survey(a.x + dx * t - dz / gap * side, a.z + dz * t + dx / gap * side, f, river, level));
		}
		double sum = 0.0;
		for (int i = 0; i <= n; i++) {
			sum += std::max(std::max(a.y - most * i, b.y - most * (n - i)) - h[i] - 10.0, 0.0);
		}
		best = std::min(best, sum / (n + 1));
	}
	std::unique_lock<QuickLock> lock(steps_mtx);
	toil_cache.emplace(k, best);
	return best;
}

// Whether a road goes from one junction to the next. Nobody builds one through the worst of the mountains
// where another way round leads to the same place: the hardest road of a ring of three, four or six is
// left out. (That never cuts a place off: whatever a ring joins stays joined without its hardest road.)
bool WorldGen::edge_exists(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const {
	if (!edge_wanted(ci, cj, dir, a, b)) {
		return false;
	}
	const uint64_t k = key(ci, cj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = built_cache[dir].find(k);
		if (it != built_cache[dir].end()) {
			return it->second;
		}
	}
	const double toil = edge_toil(ci, cj, dir, a, b);
	bool built = true;
	struct Edge {
		int64_t i, j;
		int d;
		bool operator==(const Edge &o) const { return i == o.i && j == o.j && d == o.d; }
	};
	const Edge own = { ci, cj, dir };
	auto easier = [&](const Edge &o) { // this very road, or one that is there and easier
		NodeInfo p, q;
		return o == own || (edge_wanted(o.i, o.j, o.d, p, q) && edge_toil(o.i, o.j, o.d, p, q) < toil);
	};
	auto ring = [&](const std::vector<Edge> &edges) {
		return std::find(edges.begin(), edges.end(), own) != edges.end() && std::all_of(edges.begin(), edges.end(), easier);
	};
	auto sides = [](int64_t i, int64_t j) { return std::array<Edge, 4>{ Edge{ i, j, 0 }, Edge{ i + 1, j, 1 }, Edge{ i, j + 1, 0 }, Edge{ i, j, 1 } }; };
	for (int side = 0; toil > 2.0 && built && side < (dir < 2 ? 2 : 1); side++) {
		// The lowest corner of a square of four junctions that this road belongs to.
		const int64_t i = dir == 1 ? ci - side : ci, j = dir == 0 ? cj - side : (dir == 3 ? cj - 1 : cj);
		const std::array<Edge, 4> s = sides(i, j);
		const Edge up = { i, j, 2 }, down = { i, j + 1, 3 };
		built = !(ring({ s[0], s[1], up }) || ring({ s[2], s[3], up }) || ring({ s[3], s[0], down }) || ring({ s[1], s[2], down }) || ring({ s[0], s[1], s[2], s[3] }));
		// Two squares side by side, round the road between them.
		static const int NEXT[4][2] = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } };
		for (int f = 0; built && f < 4; f++) {
			std::vector<Edge> both;
			for (const Edge &e : s) {
				if (!(e == s[f])) {
					both.push_back(e);
				}
			}
			for (const Edge &e : sides(i + NEXT[f][0], j + NEXT[f][1])) {
				if (!(e == s[f])) {
					both.push_back(e);
				}
			}
			built = !ring(both);
		}
	}
	std::unique_lock<QuickLock> lock(steps_mtx);
	return built_cache[dir].emplace(k, built).first->second;
}

bool WorldGen::edge_wanted(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const {
	static const int DI[4] = { 1, 0, 1, 1 };
	static const int DJ[4] = { 0, 1, 1, -1 };
	if (dir < 0 || dir > 3) {
		return false;
	}
	if (dir < 2) {
		if (hash01(seed, ci, cj, 200 + dir) > 0.84) {
			return false;
		}
	} else {
		// One diagonal at most per square of four cells, so diagonals never cross each other.
		int64_t sj = dir == 2 ? cj : cj - 1;
		double r = hash01(seed, ci, sj, 210);
		if (dir == 2 && !(r < 0.13)) {
			return false;
		}
		if (dir == 3 && !(r >= 0.13 && r < 0.26)) {
			return false;
		}
	}
	a = place_at(ci, cj);
	if (!a.exists) {
		return false;
	}
	b = place_at(ci + DI[dir], cj + DJ[dir]);
	if (!b.exists) {
		return false;
	}
	// No road between junctions so far apart in height that it would have to be a ramp.
	double gap = std::sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z));
	return std::fabs((double)b.y - (double)a.y) < gap * 0.1;
}

bool WorldGen::has_road(int64_t ci, int64_t cj, int64_t dir) const {
	NodeInfo a, b;
	return edge_exists(ci, cj, (int)dir, a, b);
}

// The same line with its points an even step apart.
static void even_steps(std::vector<Vec2d> &p, std::vector<uint8_t> &under) {
	const int n = (int)p.size();
	std::vector<double> s((size_t)n, 0.0);
	for (int i = 1; i < n; i++) {
		s[i] = s[i - 1] + std::hypot(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z);
	}
	const int m = std::max(4, (int)std::ceil(s[n - 1] / WorldGen::ROAD_STEP) + 1);
	std::vector<Vec2d> even((size_t)m);
	std::vector<uint8_t> bored((size_t)m);
	int k = 0;
	for (int i = 0; i < m; i++) {
		const double at = s[n - 1] * i / (m - 1);
		while (k + 2 < n && s[k + 1] < at) {
			k++;
		}
		const double t = clamp01((at - s[k]) / std::max(s[k + 1] - s[k], 1e-6));
		even[i] = { lerp(p[k].x, p[k + 1].x, t), lerp(p[k].z, p[k + 1].z, t) };
		bored[i] = under[k];
	}
	p.swap(even);
	under.swap(bored);
}

// Smoothing draws the legs of a hairpin together until they lie on top of each other, one
// high and one low. This pushes them apart again, further the more they differ in height,
// and spaces the points evenly afterwards. fixed: how many points at each end stay.
static void open_bends(std::vector<Vec2d> &p, std::vector<uint8_t> &under, int fixed, const std::function<double(double, double)> &height) {
	const double CELL_SIZE = 40.0;
	for (int round = 0; round < 24; round++) {
		const int n = (int)p.size();
		std::vector<float> h((size_t)n);
		std::unordered_map<uint64_t, std::vector<int>> grid;
		auto cell = [&](double x, double z) { return ((uint64_t)(uint32_t)(int32_t)std::floor(x / CELL_SIZE) << 32) | (uint32_t)(int32_t)std::floor(z / CELL_SIZE); };
		for (int i = 0; i < n; i++) {
			grid[cell(p[i].x, p[i].z)].push_back(i);
		}
		std::vector<Vec2d> push((size_t)n, { 0.0, 0.0 });
		std::vector<uint8_t> near((size_t)n, 0);
		bool any = false;
		for (int i = 0; i < n; i++) {
			h[i] = NAN;
		}
		auto level = [&](int i) {
			if (std::isnan(h[i])) {
				h[i] = (float)height(p[i].x, p[i].z);
			}
			return (double)h[i];
		};
		for (int i = 0; i < n; i++) {
			for (int c = 0; c < 9; c++) {
				auto it = grid.find(cell(p[i].x + (c % 3 - 1) * CELL_SIZE, p[i].z + (c / 3 - 1) * CELL_SIZE));
				if (it == grid.end()) {
					continue;
				}
				for (int j : it->second) {
					if (j < i + 5 || under[i] || under[j]) {
						continue;
					}
					double dx = p[j].x - p[i].x, dz = p[j].z - p[i].z, d2 = dx * dx + dz * dz;
					if (d2 > 40.0 * 40.0) {
						continue;
					}
					const double d = std::sqrt(d2) + 1e-6, along = (j - i) * WorldGen::ROAD_STEP;
					// Round a bend of 12 m the ends of 30 m of road are 23 m apart, of 38 m or more 24 m.
					double need = along < 38.0 ? along * 0.7 : 24.0 + std::min(std::fabs(level(i) - level(j)) * 0.8, 14.0) * smoothstep(60.0, 140.0, along);
					if (d >= need) {
						continue;
					}
					const double k = std::min((need - d) * 0.5, 2.5) / d;
					push[i].x -= dx * k;
					push[i].z -= dz * k;
					push[j].x += dx * k;
					push[j].z += dz * k;
					near[i] = near[j] = 1;
					any = true;
				}
			}
		}
		if (!any) {
			break;
		}
		for (int i = fixed; i < n - fixed; i++) {
			const double l = std::sqrt(push[i].x * push[i].x + push[i].z * push[i].z), k = l > 2.5 ? 2.5 / l : 1.0;
			p[i].x += push[i].x * k;
			p[i].z += push[i].z * k;
		}
		std::vector<Vec2d> q = p;
		for (int i = fixed; i < n - fixed; i++) {
			bool touched = false;
			for (int k = std::max(i - 8, 0); k <= std::min(i + 8, n - 1); k++) {
				touched = touched || near[k];
			}
			if (touched) {
				q[i].x = p[i].x * 0.5 + (p[i - 1].x + p[i + 1].x) * 0.25;
				q[i].z = p[i].z * 0.5 + (p[i - 1].z + p[i + 1].z) * 0.25;
			}
		}
		p.swap(q);
		even_steps(p, under); // along the longer way round
	}
}

// Opens every bend tighter than a road of its kind may have. The tip of a hairpin draws back
// until its legs are far enough apart.
static void round_bends(std::vector<Vec2d> &p, std::vector<uint8_t> &under, int fixed, double radius) {
	const double most = WorldGen::ROAD_STEP / radius;
	for (int round = 0; round < 16; round++) {
		bool any = false;
		int n = (int)p.size();
		for (int pass = 0; pass < 30; pass++) {
			for (int i = fixed; i < n - fixed; i++) {
				const double ax = p[i].x - p[i - 1].x, az = p[i].z - p[i - 1].z, bx = p[i + 1].x - p[i].x, bz = p[i + 1].z - p[i].z;
				const double cross = std::fabs(ax * bz - az * bx), dot = ax * bx + az * bz;
				if (dot > 0.0 && cross < dot * most * 0.98) {
					continue; // nearly straight on, like most of them
				}
				const double turn = std::atan2(cross, dot);
				const double allowed = most * (std::hypot(ax, az) + std::hypot(bx, bz)) / (2.0 * WorldGen::ROAD_STEP);
				if (turn > allowed) {
					const double k = 0.9 * (1.0 - allowed / turn);
					p[i].x += ((p[i - 1].x + p[i + 1].x) * 0.5 - p[i].x) * k;
					p[i].z += ((p[i - 1].z + p[i + 1].z) * 0.5 - p[i].z) * k;
					any = any || turn > allowed * 1.05;
				}
			}
		}
		if (!any) {
			break;
		}
		even_steps(p, under);
	}
}

static double least_radius(int cls) {
	return cls == 0 ? 33.0 : (cls == 1 ? 27.0 : 17.0);
}

// The sharpest bend between two points of a line, as the part of the radius it may have: 2 is a bend of
// half that radius. Measured over 12 m each way, and point by point.
static double sharpest(const std::vector<Vec2d> &p, int from, int to, double radius) {
	double most = 0.0;
	for (int i = std::max(from, 2); i <= to && i + 2 < (int)p.size(); i++) {
		const double ax = p[i].x - p[i - 2].x, az = p[i].z - p[i - 2].z, bx = p[i + 2].x - p[i].x, bz = p[i + 2].z - p[i].z;
		most = std::max(most, std::fabs(std::atan2(ax * bz - az * bx, ax * bx + az * bz)) * 2.0 / (std::hypot(ax, az) + std::hypot(bx, bz) + 1e-9));
		// All of it at one point is a corner too, though the next may turn back again.
		const double cx = p[i].x - p[i - 1].x, cz = p[i].z - p[i - 1].z, dx = p[i + 1].x - p[i].x, dz = p[i + 1].z - p[i].z;
		most = std::max(most, std::fabs(std::atan2(cx * dz - cz * dx, cx * dx + cz * dz)) * 2.0 / (std::hypot(cx, cz) + std::hypot(dx, dz) + 1e-9));
	}
	return most * radius;
}

// A road leaves its junction straight, and that piece is held still while the rest is shaped. Where the
// rest sets off another way, all of the turn is left to the last point held: a corner no lorry gets
// round, or even a fold. This gives such a corner room, by moving the road there and nothing else: it
// stays where it is near the junction (or the town) and from some 200 m beyond the corner.
static constexpr double SHARP = 1.92; // sharpest(): from here on a corner is given room

static void ease_ends(std::vector<Vec2d> &p, std::vector<uint8_t> &under, int held, double radius, WorldGen::Ease &ease) {
	const double STEP = WorldGen::ROAD_STEP, most = STEP / radius * 0.92;
	double raw_length = 0.0;
	for (size_t i = 1; i < p.size(); i++) {
		raw_length += std::hypot(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z);
	}
	const int half_way = (int)p.size() / 2;
	for (int end = 0; end < 2; end++) {
		if (end == 1) {
			std::reverse(p.begin(), p.end());
			std::reverse(under.begin(), under.end());
		}
		const int n = (int)p.size();
		std::vector<double> s((size_t)n, 0.0);
		for (int i = 1; i < n; i++) {
			s[i] = s[i - 1] + std::hypot(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z);
		}
		const double keep = end == 0 ? ease.keep_a : ease.keep_b, stop = end == 0 ? ease.stop_a : ease.stop_b;
		int pin = std::max(5, held / 2), far = std::min(held + 40, half_way - 4);
		while (pin < n - 1 && s[pin - 3] < keep) {
			pin++;
		}
		while (far > pin && s[far] > stop) {
			far--;
		}
		if (pin >= held + 4 || far < held + 14 || sharpest(p, std::max(pin, held - 6), held + 6, radius) < SHARP) {
			continue;
		}
		std::vector<Vec2d> w(p.begin() + pin - 3, p.begin() + far + 1), best;
		double least = 1e9;
		for (int round = 0; round < 60; round++) {
			const int m = (int)w.size();
			for (int pass = 0; pass < 40; pass++) {
				for (int i = 1; i + 1 < m; i++) {
					const double ax = w[i].x - w[i - 1].x, az = w[i].z - w[i - 1].z, bx = w[i + 1].x - w[i].x, bz = w[i + 1].z - w[i].z;
					const double turn = std::fabs(std::atan2(ax * bz - az * bx, ax * bx + az * bz));
					const double allowed = most * (std::hypot(ax, az) + std::hypot(bx, bz)) / (2.0 * STEP);
					if (turn <= allowed) {
						continue;
					}
					// The middle point gives way, and its neighbours the other way: so the bend spreads along the road.
					const double k = 0.45 * (1.0 - allowed / turn), mx = ((w[i - 1].x + w[i + 1].x) * 0.5 - w[i].x) * k, mz = ((w[i - 1].z + w[i + 1].z) * 0.5 - w[i].z) * k;
					for (int q = -1; q <= 1; q++) {
						if (i + q >= 3 && i + q < m - 3) {
							w[i + q].x += mx * (q == 0 ? 1.0 : -0.5);
							w[i + q].z += mz * (q == 0 ? 1.0 : -0.5);
						}
					}
				}
			}
			// Evenly spaced again, between the points that stay.
			std::vector<double> at((size_t)m, 0.0);
			for (int i = 3; i < m - 2; i++) {
				at[i] = i == 3 ? std::hypot(w[3].x - w[2].x, w[3].z - w[2].z) : at[i - 1] + std::hypot(w[i].x - w[i - 1].x, w[i].z - w[i - 1].z);
			}
			const double length = at[m - 3];
			const int parts = std::max(6, (int)std::lround(length / STEP));
			std::vector<Vec2d> even(w.begin(), w.begin() + 3);
			for (int i = 1, k = 2; i < parts; i++) {
				const double to = length * i / parts;
				while (k + 1 < m - 3 && at[k + 1] < to) {
					k++;
				}
				const double t = clamp01((to - at[k]) / std::max(at[k + 1] - at[k], 1e-6));
				even.push_back({ lerp(w[k].x, w[k + 1].x, t), lerp(w[k].z, w[k + 1].z, t) });
			}
			even.insert(even.end(), w.end() - 3, w.end());
			w.swap(even);
			const double now = sharpest(w, 2, (int)w.size() - 3, radius);
			if (now < least) {
				least = now;
				best = w;
			}
			if (now < 1.1) {
				break;
			}
		}
		if (best.empty() || least > SHARP) {
			continue; // no room for it
		}
		std::vector<uint8_t> bored(best.size());
		for (size_t i = 0; i < best.size(); i++) {
			bored[i] = under[(size_t)(pin - 3) + (size_t)std::lround((double)i * (far - pin + 3) / (double)(best.size() - 1))];
		}
		double more = -(s[far] - s[pin - 3]);
		for (size_t i = 1; i < best.size(); i++) {
			more += std::hypot(best[i].x - best[i - 1].x, best[i].z - best[i - 1].z);
		}
		(end == 0 ? ease.until_a : ease.until_b) = end == 0 ? s[far] : raw_length - s[pin - 3];
		(end == 0 ? ease.by_a : ease.by_b) = more;
		(end == 0 ? ease.pin_a : ease.pin_b) = pin - 3;
		(end == 0 ? ease.far_a : ease.far_b) = pin - 3 + (int)best.size() - 1;
		(end == 0 ? ease.was_a : ease.was_b) = far;
		best.insert(best.end(), p.begin() + far + 1, p.end());
		best.insert(best.begin(), p.begin(), p.begin() + pin - 3);
		bored.insert(bored.end(), under.begin() + far + 1, under.end());
		bored.insert(bored.begin(), under.begin(), under.begin() + pin - 3);
		p.swap(best);
		under.swap(bored);
	}
	std::reverse(p.begin(), p.end());
	std::reverse(under.begin(), under.end());
}

double WorldGen::tightest_bend(const Road &r) {
	std::vector<Vec2d> p(r.x.size());
	for (size_t i = 0; i < p.size(); i++) {
		p[i] = { r.x[i], r.z[i] };
	}
	return 1.0 / std::max(sharpest(p, 4, (int)p.size() - 5, 1.0), 1e-4);
}

// Whether a road as first laid out has such a corner where it may be moved.
bool WorldGen::has_corner(const Road &raw, const Ease &ease) {
	const int n = (int)raw.x.size();
	std::vector<Vec2d> p((size_t)n);
	std::vector<double> s((size_t)n, 0.0);
	for (int i = 0; i < n; i++) {
		p[i] = { raw.x[i], raw.z[i] };
		s[i] = i == 0 ? 0.0 : s[i - 1] + std::hypot(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z);
	}
	int i0 = 2, i1 = n - 3;
	while (i0 < i1 && s[i0] < ease.keep_a) {
		i0++;
	}
	while (i1 > i0 && s[n - 1] - s[i1] < ease.keep_b) {
		i1--;
	}
	return sharpest(p, i0, i1, least_radius(raw.cls)) >= SHARP;
}

// Smoothing draws a road off the slope it climbs: across a gully, or through a spur. This moves it
// sideways, uphill where it would stand above the land and downhill where it would lie under it, until
// it follows the hillside as a mountain road does. steep: the most it may climb; a, b: its two ends.
static void hug_slopes(std::vector<Vec2d> &p, std::vector<uint8_t> &under, int fixed, double radius, double steep, const WorldGen::NodeInfo &a, const WorldGen::NodeInfo &b, const std::function<double(double, double)> &height) {
	const double ASIDE = 9.0, STEP = WorldGen::ROAD_STEP;
	std::vector<double> ground, y, over, shift, soft;
	for (int round = 0; round < 18; round++) {
		const int n = (int)p.size();
		ground.resize((size_t)n);
		for (int i = 0; i < n; i++) {
			ground[i] = height(p[i].x, p[i].z);
		}
		// Half way between the lowest line above the land and the highest below it.
		y = ground;
		over = ground;
		for (int i = 1; i < n; i++) {
			over[i] = std::max(over[i], over[i - 1] - steep * STEP);
			y[i] = std::min(y[i], y[i - 1] + steep * STEP);
		}
		for (int i = n - 2; i >= 0; i--) {
			over[i] = std::max(over[i], over[i + 1] - steep * STEP);
			y[i] = std::min(y[i], y[i + 1] + steep * STEP);
		}
		shift.assign((size_t)n, 0.0);
		bool any = false;
		for (int i = 0; i < n; i++) {
			const double da = steep * std::max(i * STEP - a.radius - 30.0, 0.0), db = steep * std::max((n - 1 - i) * STEP - b.radius - 30.0, 0.0);
			const double lo = std::max(a.y - da, b.y - db), hi = std::max(lo, std::min(a.y + da, b.y + db));
			const double off = std::clamp(y[i] + std::min((over[i] - y[i]) * 0.5, 10.0), lo, hi) - ground[i];
			if (i < fixed || i >= n - fixed || std::fabs(off) < 2.5 || off < -45.0 || under[i] || ground[i] < 2.0) {
				continue;
			}
			const double dx = p[i + 1].x - p[i - 1].x, dz = p[i + 1].z - p[i - 1].z, l = std::hypot(dx, dz) + 1e-9;
			const double across = (height(p[i].x - dz / l * ASIDE, p[i].z + dx / l * ASIDE) - height(p[i].x + dz / l * ASIDE, p[i].z - dx / l * ASIDE)) / (2.0 * ASIDE);
			if (std::fabs(across) > 0.07) {
				shift[i] = std::clamp(off / across * 0.6, -7.0, 7.0); // to the right
				any = any || std::fabs(off) > 4.0;
			}
		}
		if (!any) {
			break;
		}
		for (int pass = 0; pass < 6; pass++) {
			soft = shift;
			for (int i = 1; i + 1 < n; i++) {
				shift[i] = soft[i] * 0.5 + (soft[i - 1] + soft[i + 1]) * 0.25;
			}
		}
		std::vector<Vec2d> q = p;
		for (int i = fixed; i < n - fixed; i++) {
			if (under[i] || under[i - 1] || under[i + 1]) {
				continue;
			}
			const double dx = p[i + 1].x - p[i - 1].x, dz = p[i + 1].z - p[i - 1].z, l = std::hypot(dx, dz) + 1e-9;
			q[i].x -= dz / l * shift[i];
			q[i].z += dx / l * shift[i];
		}
		p.swap(q);
		even_steps(p, under);
		round_bends(p, under, fixed, radius);
	}
}

// Whether a road of this rank gets a viaduct (or a tunnel) over dry land, "top" metres off it at the
// most and "length" metres long. A main road crosses a valley high up; a small one bridges a gully, and
// goes on banks and through cuttings for as long as the ground can hold them.
bool WorldGen::worth_building(int cls, bool above, double top, double length) {
	static const double VIADUCT[3] = { 11.0, 12.0, 14.0 }, SPAN[3] = { 1e9, 320.0, 84.0 };
	static const double TUNNEL[3] = { 16.0, 17.0, 19.0 }, BORE[3] = { 1e9, 600.0, 240.0 };
	const double BANK = 23.0; // the highest bank and the deepest cutting there can be
	return top > (above ? VIADUCT : TUNNEL)[cls] && (length <= (above ? SPAN : BORE)[cls] || top > BANK);
}

// How high the motorway is where a road crosses it: as if there were no railways, or as it really is.
double WorldGen::laid_height(const Crossing &c, bool railed) const {
	return (railed ? motorway(c.si, c.sj, c.dir) : laid_motorway(c.si, c.sj, c.dir))->at(c.along_m).y;
}

std::unique_ptr<WorldGen::Road> WorldGen::generate_road(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b, bool railed, const Road *was, Ease *ease) const {
	auto road = std::make_unique<Road>();
	road->ci = ci;
	road->cj = cj;
	road->dir = dir;
	road->laid = was ? 2 : (railed ? 1 : 0);
	road->a = a;
	road->b = b;

	road->cls = road_class(ci, cj, dir, a, b);
	road->half_width = road->cls == 0 ? 4.2 : (road->cls == 1 ? 3.3 : 2.4);
	road->lane_width = road->half_width;
	road->speed_limit = road->cls == 0 ? 100.0f : (road->cls == 1 ? 80.0f : 50.0f);
	double local_twist = 0.6 + 0.9 * hash01(seed, ci, cj, 230 + dir);
	// As steep as a road of this kind may ever be. Real passes are no steeper.
	const double gtop = road->cls == 0 ? 0.105 : (road->cls == 1 ? 0.13 : 0.16);
	double k_slope = (road->cls == 0 ? 2.5 : (road->cls == 1 ? 5.0 : 9.0)) * road_twist * local_twist;

	// --- A* over a coarse grid, trading distance against slope and water.
	// A tunnel costs a small road more than it is worth, unless it is a short one.
	const double bore_most = road->cls == 0 ? 560.0 : (road->cls == 1 ? 480.0 : 230.0), bore_cost = road->cls == 0 ? 2.0 : (road->cls == 1 ? 4.0 : 9.0);
	const double G = 40.0;
	double minx = std::min(a.x, b.x) - ROAD_MARGIN, maxx = std::max(a.x, b.x) + ROAD_MARGIN;
	double minz = std::min(a.z, b.z) - ROAD_MARGIN, maxz = std::max(a.z, b.z) + ROAD_MARGIN;
	int64_t gx0 = ifloor(minx / G), gz0 = ifloor(minz / G);
	int W = (int)(ifloor(maxx / G) - gx0) + 1, H = (int)(ifloor(maxz / G) - gz0) + 1;
	land->prepare(std::min(a.x, b.x) - 300.0, std::min(a.z, b.z) - 300.0, std::max(a.x, b.x) + 300.0, std::max(a.z, b.z) + 300.0);
	std::vector<float> hcache((size_t)W * H, NAN);
	auto hget = [&](int gx, int gz) -> float {
		float &v = hcache[(size_t)gz * W + gx];
		if (std::isnan(v)) {
			v = (float)base_height((double)(gx0 + gx) * G, (double)(gz0 + gz) * G);
		}
		return v;
	};
	std::vector<WetPoint> wet((size_t)W * H); // rivers and lakes, by the same grid
	std::vector<uint8_t> wet_known((size_t)W * H, 0);
	auto wget = [&](int gx, int gz) -> const WetPoint & {
		size_t q = (size_t)gz * W + gx;
		if (!wet_known[q]) {
			wet_known[q] = 1;
			wet[q] = wet_point(*land, (double)(gx0 + gx) * G, (double)(gz0 + gz) * G, hget(gx, gz));
		}
		return wet[q];
	};
	// was: this road as it would be without railways, if it has to go another way because of one. It stays as it is near
	// both ends, so that the settlements there do too.
	std::vector<RailPoint> rails; // railways, by the same grid
	if (was) {
		rail_grid((double)gx0 * G, (double)gz0 * G, G, W, H, ci, cj, dir, rails);
	}
	// Each road leaves its junction straight along its own compass direction
	// for a while, and no road may pass close to a junction outside its own
	// sector. That keeps roads to the same junction from sharing a valley and
	// lying on top of each other at different heights.
	// Main and secondary roads may bore through a ridge, well away from settlements.
	const double town_a = place_radius(ci, cj, a), town_b = place_radius(b.ci, b.cj, b);
	const double clear_a = std::max(330.0, town_a * 1.45 + 60.0), clear_b = std::max(330.0, town_b * 1.45 + 60.0);
	const bool may_bore = road->cls != 2 && hash01(seed, ci, cj, 240 + dir) < 0.75;
	const double same_a = std::max(330.0, town_a * 1.22 + 70.0), same_b = std::max(330.0, town_b * 1.22 + 70.0), SHIFT = 150.0;
	std::vector<uint8_t> near_was(was ? (size_t)W * H : 0, 0); // close to where it was
	for (size_t i = 0; was && i < was->x.size(); i += 3) {
		const int wx = (int)(ifloor(was->x[i] / G) - gx0), wz = (int)(ifloor(was->z[i] / G) - gz0);
		for (int q = std::max(wz - 1, 0); q <= std::min(wz + 2, H - 1); q++) {
			for (int p = std::max(wx - 1, 0); p <= std::min(wx + 2, W - 1); p++) {
				near_was[(size_t)q * W + p] = 1;
			}
		}
	}
	static const double EX[4] = { 1.0, 0.0, 0.70710678, 0.70710678 };
	static const double EZ[4] = { 0.0, 1.0, 0.70710678, -0.70710678 };
	const double ux = EX[dir] * std::cos(a.turn) - EZ[dir] * std::sin(a.turn), uz = EX[dir] * std::sin(a.turn) + EZ[dir] * std::cos(a.turn);
	const double vx = EX[dir] * std::cos(b.turn) - EZ[dir] * std::sin(b.turn), vz = EX[dir] * std::sin(b.turn) + EZ[dir] * std::cos(b.turn);
	// Settlements near its way that it does not go to.
	std::vector<std::array<double, 3>> others;
	for (int64_t oj = std::min(cj, b.cj) - 1; oj <= std::max(cj, b.cj) + 1; oj++) {
		for (int64_t oi = std::min(ci, b.ci) - 1; oi <= std::max(ci, b.ci) + 1; oi++) {
			if ((oi == ci && oj == cj) || (oi == b.ci && oj == b.cj)) {
				continue;
			}
			NodeInfo o = place_at(oi, oj);
			if (o.exists) {
				others.push_back({ o.x, o.z, std::max(place_radius(oi, oj, o) * 1.3 + 90.0, 260.0) });
			}
		}
	}
	// Motorways are crossed squarely, on a bridge, and nowhere near where they meet.
	const std::vector<std::shared_ptr<const Motorway>> wide = motorways_in(minx, minz, maxx, maxz, !railed);
	std::vector<uint8_t> beside((size_t)W * H, 0);
	for (const auto &m : wide) {
		for (size_t i = 0; i < m->x.size(); i += 5) {
			const int mx = (int)(ifloor(m->x[i] / G) - gx0), mz = (int)(ifloor(m->z[i] / G) - gz0);
			for (int q = std::max(mz - 3, 0); q <= std::min(mz + 4, H - 1); q++) {
				for (int p = std::max(mx - 3, 0); p <= std::min(mx + 4, W - 1); p++) {
					const double ddx = (double)(gx0 + p) * G - m->x[i], ddz = (double)(gz0 + q) * G - m->z[i];
					if (ddx * ddx + ddz * ddz < 115.0 * 115.0) {
						beside[(size_t)q * W + p] = 1;
					}
				}
			}
		}
		for (int e = 0; e < 2; e++) {
			const Hub h = hub_at(m->si + (e && m->dir == 0), m->sj + (e && m->dir == 1));
			if (h.junction) {
				others.push_back({ h.x, h.z, 640.0 });
			}
		}
	}
	const double node_gap = std::sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z));
	const double stub = std::min(220.0, node_gap * 0.3);
	const double keep_a = std::max(stub * 1.3, town_a * 1.2), keep_b = std::max(stub * 1.3, town_b * 1.2);
	const double sax = a.x + ux * stub, saz = a.z + uz * stub;
	const double sbx = b.x - vx * stub, sbz = b.z - vz * stub;
	int sx = (int)(std::llround(sax / G) - gx0), sz = (int)(std::llround(saz / G) - gz0);
	int tx = (int)(std::llround(sbx / G) - gx0), tz = (int)(std::llround(sbz / G) - gz0);
	sx = std::clamp(sx, 0, W - 1);
	sz = std::clamp(sz, 0, H - 1);
	tx = std::clamp(tx, 0, W - 1);
	tz = std::clamp(tz, 0, H - 1);

	// The roads from the same two junctions to their other neighbours keep to ground of their own: whatever is
	// nearer to the straight line of another road than to this one's is left to that road.
	std::vector<std::array<double, 4>> rivals;
	for (const NodeInfo *n : { &a, &b }) {
		static const int DI[4] = { 1, 0, 1, 1 }, DJ[4] = { 0, 1, 1, -1 };
		for (int d = 0; d < 4; d++) {
			for (int in = 0; in < 2; in++) {
				const int64_t fi = in ? n->ci - DI[d] : n->ci, fj = in ? n->cj - DJ[d] : n->cj;
				NodeInfo p, q;
				if ((fi != ci || fj != cj || d != dir) && edge_wanted(fi, fj, d, p, q)) {
					rivals.push_back({ p.x, p.z, q.x - p.x, q.z - p.z });
				}
			}
		}
	}
	std::vector<uint8_t> whose((size_t)W * H, 0); // 1 this road's ground, 2 another's
	auto foreign = [&](int gx, int gz) {
		uint8_t &v = whose[(size_t)gz * W + gx];
		if (v == 0) {
			const double x = (double)(gx0 + gx) * G, z = (double)(gz0 + gz) * G;
			auto away = [&](double px, double pz, double dx, double dz) {
				const double t = clamp01(((x - px) * dx + (z - pz) * dz) / (dx * dx + dz * dz + 1e-9));
				return std::hypot(x - px - dx * t, z - pz - dz * t);
			};
			const double own = away(a.x, a.z, b.x - a.x, b.z - a.z);
			v = 1;
			for (const auto &r : rivals) {
				v = own > 60.0 && away(r[0], r[1], r[2], r[3]) < own ? 2 : v;
			}
		}
		return v == 2;
	};

	std::vector<float> gcost((size_t)W * H, 1e30f);
	std::vector<int32_t> parent((size_t)W * H, -1);
	std::vector<uint8_t> closed((size_t)W * H, 0);
	typedef std::pair<float, int32_t> QE;
	std::priority_queue<QE, std::vector<QE>, std::greater<QE>> open;
	static const int NB[16][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 2, 1 }, { 2, -1 }, { -2, 1 }, { -2, -1 }, { 1, 2 }, { 1, -2 }, { -1, 2 }, { -1, -2 } };
	int start = sz * W + sx, goal = tz * W + tx;
	gcost[start] = 0.0f;
	// The height of the road itself on its way: it follows the ground as well as its climb allows. What
	// counts is how far that leaves it off the land, not how rough the land is.
	std::vector<float> level((size_t)W * H, 0.0f);
	level[start] = (float)a.y;
	static const double OFF[3] = { 1.2, 3.0, 5.0 };
	const double SLOPE = 0.6, ROUGH = 0.2, BANK = 12.0;
	const double grade = gtop * 0.85, off_cost = OFF[road->cls];
	const double off_most = road->cls == 0 ? 14.0 : (road->cls == 1 ? 30.0 : 400.0); // what a tunnel costs it
	open.push({ 0.0f, start });
	// Straight line between the nodes, used to keep the road in its own corridor.
	double lx = b.x - a.x, lz = b.z - a.z;
	double llen = std::sqrt(lx * lx + lz * lz) + 1e-6;
	lx /= llen;
	lz /= llen;
	while (!open.empty()) {
		int cur = open.top().second;
		open.pop();
		if (closed[cur]) {
			continue;
		}
		closed[cur] = 1;
		if (cur == goal) {
			break;
		}
		int cxg = cur % W, czg = cur / W;
		float hc = hget(cxg, czg);
		const double hr = level[cur];
		// The way it came here. Nobody turns round inside a mountain, or at the mouth of a tunnel.
		double came_x = 0.0, came_z = 0.0;
		bool came_bored = false;
		if (parent[cur] >= 0) {
			came_x = cxg - parent[cur] % W;
			came_z = czg - parent[cur] / W;
			const double l = std::sqrt(came_x * came_x + came_z * came_z);
			came_x /= l;
			came_z /= l;
			came_bored = l > 2.5;
		}
		auto ahead = [&](int n) {
			const double l = std::sqrt((double)(NB[n][0] * NB[n][0] + NB[n][1] * NB[n][1]));
			return parent[cur] < 0 ? 1.0 : (came_x * NB[n][0] + came_z * NB[n][1]) / l;
		};
		for (int n = 0; may_bore && n < 16; n++) {
			if (ahead(n) < 0.7) {
				continue;
			}
			// A tunnel starts where the ground rises steeply ahead, stays under
			// good cover, and comes out at about the same height.
			double unit = G * std::sqrt((double)(NB[n][0] * NB[n][0] + NB[n][1] * NB[n][1]));
			int x1 = cxg + NB[n][0], z1 = czg + NB[n][1];
			if (x1 < 0 || z1 < 0 || x1 >= W || z1 >= H || hc < 8.0f || (hget(x1, z1) - hc) < unit * 0.17) {
				continue;
			}
			for (int k = 2; unit * k <= bore_most; k++) {
				int nx = cxg + NB[n][0] * k, nz = czg + NB[n][1] * k;
				if (nx < 0 || nz < 0 || nx >= W || nz >= H) {
					break;
				}
				double dist = unit * k;
				float hn = hget(nx, nz);
				if (dist < 110.0 || hn < 8.0f || std::fabs(hn - hc) > dist * 0.055) {
					continue;
				}
				if (hget(nx - NB[n][0], nz - NB[n][1]) - hn < unit * 0.17) {
					continue;
				}
				double x0w = (double)(gx0 + cxg) * G, z0w = (double)(gz0 + czg) * G, x1w = (double)(gx0 + nx) * G, z1w = (double)(gz0 + nz) * G;
				auto far = [&](double x, double z) {
					double dax = x - a.x, daz = z - a.z, dbx = x - b.x, dbz = z - b.z;
					return dax * dax + daz * daz > clear_a * clear_a && dbx * dbx + dbz * dbz > clear_b * clear_b && std::fabs(dax * lz - daz * lx) < 450.0;
				};
				if (!far(x0w, z0w) || !far(x1w, z1w)) {
					continue;
				}
				bool covered = true;
				for (int m = 1; m < k && covered; m++) {
					double line = lerp((double)hc, (double)hn, (double)m / k);
					double need = (m == 1 || m == k - 1) ? 6.0 : 13.0;
					covered = hget(cxg + NB[n][0] * m, czg + NB[n][1] * m) - line > need && !beside[(size_t)(czg + NB[n][1] * m) * W + cxg + NB[n][0] * m];
				}
				if (!covered) {
					continue;
				}
				int ni = nz * W + nx;
				float ng = gcost[cur] + (float)(dist * bore_cost + 1200.0);
				if (!closed[ni] && ng < gcost[ni]) {
					gcost[ni] = ng;
					parent[ni] = cur;
					level[ni] = (float)std::clamp((double)hn, hr - dist * grade, hr + dist * grade);
					double hx = (double)(tx - nx) * G, hz = (double)(tz - nz) * G;
					open.push({ ng + (float)std::sqrt(hx * hx + hz * hz), ni });
				}
			}
		}
		for (int n = 0; n < 16; n++) {
			int nx = cxg + NB[n][0], nz = czg + NB[n][1];
			if (nx < 0 || nz < 0 || nx >= W || nz >= H) {
				continue;
			}
			int ni = nz * W + nx;
			if (closed[ni]) {
				continue;
			}
			const double on = ahead(n);
			if (on < -0.8 || (came_bored && on < 0.5)) {
				continue;
			}
			double dist = G * std::sqrt((double)(NB[n][0] * NB[n][0] + NB[n][1] * NB[n][1]));
			float hn = hget(nx, nz);
			const double ground = std::max((double)hn, 2.2), to = std::clamp(ground, hr - dist * grade, hr + dist * grade);
			const double sr = std::fabs(to - hr) / dist / 0.07, off_land = std::max(std::fabs(to - ground) - BANK, 0.0) / 8.0;
			double cost = dist * (1.0 + k_slope * SLOPE * sr * sr + std::min(off_cost * off_land * off_land, off_most));
			if (ni == goal) {
				cost += 900.0 * std::max(std::fabs(to - b.y) - BANK, 0.0); // it has to arrive at the height of the junction
			}
			// Along a steep hillside there is more to dig than on a gentle one.
			cost += dist * ROUGH * std::min(std::fabs((double)hn - (double)hc) / dist / 0.07, 6.0);
			if (hn < 1.2) {
				cost += dist * 9.0; // water: possible, as a bridge, but expensive
			}
			cost += wet_cost(wget(nx, nz), NB[n][0] * G, NB[n][1] * G);
			cost += 250.0 * (1.0 - on) * (1.0 - on); // a few long legs up a mountain, not many short ones
			if (foreign(nx, nz)) {
				cost += dist * 14.0;
			}
			if (!rails.empty()) {
				cost += rail_cost(rails[(size_t)ni], NB[n][0] * G, NB[n][1] * G);
			}
			if (was && !near_was[(size_t)ni]) {
				const double px = (double)(gx0 + nx) * G, pz = (double)(gz0 + nz) * G;
				if (std::hypot(px - a.x, pz - a.z) < same_a + SHIFT || std::hypot(px - b.x, pz - b.z) < same_b + SHIFT) {
					cost += dist * 30.0;
				}
			}
			if (hn > 1250.0) {
				cost += dist * 3.0;
			}
			if (beside[ni]) {
				cost += dist * 5.0;
			}
			double wx = (double)(gx0 + nx) * G - a.x, wz = (double)(gz0 + nz) * G - a.z;
			double off = std::fabs(wx * lz - wz * lx);
			if (off > 450.0) {
				cost += dist * (off - 450.0) / 120.0;
			}
			double da = std::sqrt(wx * wx + wz * wz);
			if (da < keep_a && (wx * ux + wz * uz) < da * (da < stub * 1.3 ? 0.93 : 0.9)) {
				cost += dist * 12.0;
			} else if (da < std::max(1100.0, keep_a) && (wx * ux + wz * uz) < da * 0.92) {
				cost += dist * 8.0; // further out too, two roads should not end up in one place
			}
			double bxo = (double)(gx0 + nx) * G - b.x, bzo = (double)(gz0 + nz) * G - b.z;
			double db = std::sqrt(bxo * bxo + bzo * bzo);
			if (db < keep_b && -(bxo * vx + bzo * vz) < db * (db < stub * 1.3 ? 0.93 : 0.9)) {
				cost += dist * 12.0;
			} else if (db < std::max(1100.0, keep_b) && -(bxo * vx + bzo * vz) < db * 0.92) {
				cost += dist * 8.0;
			}
			for (const auto &o : others) {
				double ox = (double)(gx0 + nx) * G - o[0], oz = (double)(gz0 + nz) * G - o[1];
				if (ox * ox + oz * oz < o[2] * o[2]) {
					cost += dist * 14.0;
				}
			}
			float ng = gcost[cur] + (float)cost;
			if (ng < gcost[ni]) {
				gcost[ni] = ng;
				parent[ni] = cur;
				level[ni] = (float)to;
				double hx = (double)(tx - nx) * G, hz = (double)(tz - nz) * G;
				open.push({ ng + (float)std::sqrt(hx * hx + hz * hz), ni });
			}
		}
	}
	std::vector<Vec2d> path;
	std::vector<uint8_t> bored; // 1 where the path goes on underground from this point
	if (parent[goal] >= 0 || goal == start) {
		for (int cur = goal; cur >= 0; cur = parent[cur]) {
			path.push_back({ (double)(gx0 + cur % W) * G, (double)(gz0 + cur / W) * G });
		}
		std::reverse(path.begin(), path.end());
		// Fill the leaps with points, so that they are smoothed like the rest.
		std::vector<Vec2d> filled;
		for (size_t i = 0; i < path.size(); i++) {
			filled.push_back(path[i]);
			bored.push_back(0);
			if (i + 1 < path.size()) {
				double dx = path[i + 1].x - path[i].x, dz = path[i + 1].z - path[i].z;
				int parts = (int)std::floor(std::sqrt(dx * dx + dz * dz) / G);
				if (parts > 2) {
					bored.back() = 1;
					for (int k = 1; k < parts; k++) {
						filled.push_back({ path[i].x + dx * k / parts, path[i].z + dz * k / parts });
						bored.push_back(1);
					}
				}
			}
		}
		path.swap(filled);
	}
	if (path.size() < 2) {
		path.clear();
		path.push_back({ sax, saz });
		path.push_back({ sbx, sbz });
		bored.assign(2, 0);
	}
	path.front() = { sax, saz };
	path.back() = { sbx, sbz };
	// The straight runs out of each junction.
	{
		int stub_pts = std::max(2, (int)std::floor(stub / G));
		std::vector<Vec2d> full;
		for (int i = 0; i < stub_pts; i++) {
			double t = stub * (double)i / (double)stub_pts;
			full.push_back({ a.x + ux * t, a.z + uz * t });
		}
		full.insert(full.end(), path.begin(), path.end());
		for (int i = stub_pts - 1; i >= 0; i--) {
			double t = stub * (double)i / (double)stub_pts;
			full.push_back({ b.x - vx * t, b.z - vz * t });
		}
		path.swap(full);
		bored.insert(bored.begin(), (size_t)stub_pts, 0);
		bored.resize(path.size(), 0);
	}

	// --- Smooth the grid path, then resample it evenly. On a steep slope only a little: the turns
	// there are what takes the road up it. ease: how much each point gives way.
	auto laplace = [](std::vector<Vec2d> &p, int iterations, int pin, const std::vector<double> *ease = nullptr) {
		std::vector<Vec2d> q(p.size());
		for (int it = 0; it < iterations; it++) {
			q = p;
			for (size_t i = pin; i + pin < p.size(); i++) {
				const double k = ease ? (*ease)[i] : 0.5;
				q[i].x = p[i].x * (1.0 - k) + (p[i - 1].x + p[i + 1].x) * k * 0.5;
				q[i].z = p[i].z * (1.0 - k) + (p[i - 1].z + p[i + 1].z) * k * 0.5;
			}
			p.swap(q);
		}
	};
	std::vector<double> give(path.size(), 0.5);
	{
		std::vector<double> steep(path.size(), 0.0);
		for (size_t i = 0; i < path.size(); i++) {
			const double x = path[i].x, z = path[i].z;
			steep[i] = std::hypot(base_height(x + G, z) - base_height(x - G, z), base_height(x, z + G) - base_height(x, z - G)) / (2.0 * G);
		}
		for (size_t i = 0; i < path.size(); i++) {
			double sum = 0.0;
			for (int k = -3; k <= 3; k++) {
				sum += steep[(size_t)std::clamp<int64_t>((int64_t)i + k, 0, (int64_t)path.size() - 1)] / 7.0;
			}
			give[i] = lerp(0.5, 0.05, smoothstep(gtop * 0.7, gtop * 1.6, sum));
		}
	}
	if (path.size() > 2) {
		laplace(path, road->cls == 0 ? 10 : 6, 1, &give);
	}
	std::vector<double> cum(path.size(), 0.0);
	for (size_t i = 1; i < path.size(); i++) {
		double dx = path[i].x - path[i - 1].x, dz = path[i].z - path[i - 1].z;
		cum[i] = cum[i - 1] + std::sqrt(dx * dx + dz * dz);
	}
	double total = cum.back();
	int count = std::max(4, (int)std::ceil(total / ROAD_STEP) + 1);
	std::vector<Vec2d> pts((size_t)count);
	std::vector<uint8_t> under((size_t)count, 0);
	std::vector<double> yields((size_t)count, 0.5);
	size_t seg = 0;
	for (int i = 0; i < count; i++) {
		double s = total * (double)i / (double)(count - 1);
		while (seg + 2 < path.size() && cum[seg + 1] < s) {
			seg++;
		}
		double span = std::max(cum[seg + 1] - cum[seg], 1e-6);
		under[i] = bored[seg];
		yields[i] = give[seg];
		double t = clamp01((s - cum[seg]) / span);
		const Vec2d &p1 = path[seg], &p2 = path[seg + 1];
		const Vec2d &p0 = seg > 0 ? path[seg - 1] : p1;
		const Vec2d &p3 = seg + 2 < path.size() ? path[seg + 2] : p2;
		double t2 = t * t, t3 = t2 * t;
		pts[i].x = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3);
		pts[i].z = 0.5 * ((2.0 * p1.z) + (-p0.z + p2.z) * t + (2.0 * p0.z - 5.0 * p1.z + 4.0 * p2.z - p3.z) * t2 + (-p0.z + 3.0 * p1.z - 3.0 * p2.z + p3.z) * t3);
	}
	laplace(pts, road->cls == 0 ? 60 : (road->cls == 1 ? 36 : 20), 1, &yields);
	{
		const int held = std::max(2, (int)(stub * 0.7 / WorldGen::ROAD_STEP));
		const double radius = least_radius(road->cls);
		auto land_at = [this](double x, double z) { return base_height(x, z); };
		open_bends(pts, under, held, land_at);
		hug_slopes(pts, under, held, radius, gtop * 0.92, a, b, land_at);
		open_bends(pts, under, held, land_at);
		round_bends(pts, under, held, radius);
		laplace(pts, 10, held); // into a bend and out of it by degrees
	}

	size_t same_from = 0, same_to = 0; // points at the start and at the end that are just where they were
	if (was) {
		const size_t m = was->x.size();
		size_t i0 = 0, i1 = 0;
		while (i0 + 1 < m && std::hypot(was->x[i0 + 1] - a.x, was->z[i0 + 1] - a.z) < same_a) {
			i0++;
		}
		while (i1 + 1 < m && std::hypot(was->x[m - 2 - i1] - b.x, was->z[m - 2 - i1] - b.z) < same_b) {
			i1++;
		}
		const size_t c0 = pts.size();
		const int64_t room = (int64_t)std::min(m, c0) - (int64_t)(i0 + i1) - 8;
		const size_t shift = (size_t)std::clamp<int64_t>(room / 2, 0, (int64_t)(SHIFT / ROAD_STEP));
		if (shift < 8) {
			return std::make_unique<Road>(*was); // two towns so close together that there is no other way
		}
		{
			std::vector<Vec2d> mid;
			std::vector<uint8_t> dark;
			for (size_t i = i0; i < c0 - i1; i++) {
				Vec2d p = pts[i];
				const double t = 1.0 - smoothstep(0.0, 1.0, (double)(i - i0) / (double)shift), u = 1.0 - smoothstep(0.0, 1.0, (double)(c0 - 1 - i1 - i) / (double)shift);
				if (t > 0.0) {
					p = { lerp(p.x, was->x[i], t), lerp(p.z, was->z[i], t) };
				} else if (u > 0.0) {
					const size_t k = m - (c0 - i);
					p = { lerp(p.x, was->x[k], u), lerp(p.z, was->z[k], u) };
				}
				mid.push_back(p);
				dark.push_back(under[i]);
			}
			laplace(mid, 8, 1);
			std::vector<Vec2d> all;
			std::vector<uint8_t> dim;
			for (size_t i = 0; i < i0; i++) {
				all.push_back({ was->x[i], was->z[i] });
				dim.push_back(0);
			}
			double len = 0.0, gone = 0.0;
			for (size_t i = 1; i < mid.size(); i++) {
				len += std::hypot(mid[i].x - mid[i - 1].x, mid[i].z - mid[i - 1].z);
			}
			const int parts = std::max(1, (int)std::round(len / ROAD_STEP));
			size_t at = 0;
			for (int k = 0; k <= parts; k++) {
				const double to = len * k / parts;
				double l = std::hypot(mid[at + 1].x - mid[at].x, mid[at + 1].z - mid[at].z);
				while (at + 2 < mid.size() && gone + l < to) {
					gone += l;
					at++;
					l = std::hypot(mid[at + 1].x - mid[at].x, mid[at + 1].z - mid[at].z);
				}
				const double t = clamp01((to - gone) / std::max(l, 1e-6));
				all.push_back({ lerp(mid[at].x, mid[at + 1].x, t), lerp(mid[at].z, mid[at + 1].z, t) });
				dim.push_back(dark[at]);
			}
			for (size_t i = m - i1; i < m; i++) {
				all.push_back({ was->x[i], was->z[i] });
				dim.push_back(0);
			}
			pts.swap(all);
			under.swap(dim);
			same_from = i0 + 1;
			same_to = i1 + 1;
		}
	}
	if (ease) {
		ease_ends(pts, under, std::max(2, (int)(stub * 0.7 / WorldGen::ROAD_STEP)), least_radius(road->cls), *ease);
		same_from = same_to = 0; // keep_unmoved() sees to the heights
	}

	size_t n = pts.size();
	road->x.resize(n);
	road->z.resize(n);
	road->y.resize(n);
	road->bank.assign(n, 0.0f);
	road->drop_l.assign(n, 0.0f);
	road->drop_r.assign(n, 0.0f);
	road->bridge.assign(n, 0);
	std::vector<double> s(n, 0.0), raw(n), ground(n);
	for (size_t i = 0; i < n; i++) {
		road->x[i] = pts[i].x;
		road->z[i] = pts[i].z;
		if (i > 0) {
			double dx = pts[i].x - pts[i - 1].x, dz = pts[i].z - pts[i - 1].z;
			s[i] = s[i - 1] + std::sqrt(dx * dx + dz * dz);
		}
		ground[i] = base_height(pts[i].x, pts[i].z);
		raw[i] = ground[i] < 1.0 ? 4.0 : std::max(ground[i], 2.2);
	}
	road->length = s[n - 1];
	// Underground the road runs straight from one side to the other.
	for (size_t i = 0; i < n; i++) {
		if (!under[i]) {
			continue;
		}
		size_t j = i;
		while (j + 1 < n && under[j + 1]) {
			j++;
		}
		double y0 = raw[i], y1 = raw[j];
		for (size_t k = i; k <= j; k++) {
			raw[k] = lerp(y0, y1, j > i ? (double)(k - i) / (double)(j - i) : 0.0);
		}
		i = j;
	}

	// --- Elevation profile: follow the ground, smoothed and limited in gradient.
	auto pin_ends = [&](std::vector<double> &yv) {
		for (size_t i = 0; i < n; i++) {
			if (s[i] <= a.radius + 8.0) {
				yv[i] = a.y;
			}
			if (road->length - s[i] <= b.radius + 8.0) {
				yv[i] = b.y;
			}
		}
	};
	std::vector<double> yv = raw, tmp(n);
	pin_ends(yv);
	int window = road->cls == 0 ? 10 : (road->cls == 1 ? 7 : 4);
	for (int pass = 0; pass < 3; pass++) {
		for (size_t i = 0; i < n; i++) {
			double sum = 0.0, wsum = 0.0;
			for (int k = -window; k <= window; k++) {
				int64_t j = (int64_t)i + k;
				if (j < 0 || j >= (int64_t)n) {
					continue;
				}
				double w = 1.0 - std::fabs((double)k) / (double)(window + 1);
				sum += yv[(size_t)j] * w;
				wsum += w;
			}
			tmp[i] = sum / wsum;
		}
		yv = tmp;
		pin_ends(yv);
	}
	// In a bend a road climbs less, the tighter the less. c: metres along it, a bend counting for less.
	std::vector<double> c(n, 0.0);
	for (size_t i = 1; i < n; i++) {
		const size_t k0 = i > 3 ? i - 3 : 0, k1 = std::min(i + 2, n - 1), m = (k0 + k1) / 2;
		const double ax = pts[m].x - pts[k0].x, az = pts[m].z - pts[k0].z, bx = pts[k1].x - pts[m].x, bz = pts[k1].z - pts[m].z;
		const double turn = std::fabs(std::atan2(ax * bz - az * bx, ax * bx + az * bz)) / std::max((s[k1] - s[k0]) * 0.5, 1.0);
		c[i] = c[i - 1] + (s[i] - s[i - 1]) * (1.0 - 0.45 * clamp01(turn * 24.0));
	}
	double gmax = road->cls == 0 ? 0.07 : (road->cls == 1 ? 0.10 : 0.14);
	// Where the two ends are further apart in height than that allows, climb
	// evenly along the whole road rather than leaving one sudden ramp.
	double free_len = std::max(c[n - 1] - a.radius - b.radius - 70.0, 50.0);
	gmax = std::max(gmax, std::fabs(b.y - a.y) / free_len * 1.08);
	// The nearest thing to a wanted profile that is nowhere steeper than g: half way between the
	// lowest such line above it and the highest below it, so that cuttings and banks are shared. But where
	// they are far apart it keeps down: a road goes through a mountain rather than up to it on stilts.
	const double stand = road->cls == 2 ? 12.0 : 8.0;
	std::vector<double> above(n), below(n);
	auto limit = [&](std::vector<double> &y, double g) {
		above = y;
		below = y;
		for (size_t i = 1; i < n; i++) {
			const double lim = g * (c[i] - c[i - 1]);
			above[i] = std::max(above[i], above[i - 1] - lim);
			below[i] = std::min(below[i], below[i - 1] + lim);
		}
		for (size_t i = n - 1; i-- > 0;) {
			const double lim = g * (c[i + 1] - c[i]);
			above[i] = std::max(above[i], above[i + 1] - lim);
			below[i] = std::min(below[i], below[i + 1] + lim);
		}
		for (size_t i = 0; i < n; i++) {
			// It leaves the level of a junction gradually, as settle_ends() has it.
			const double bow = std::min(g / 0.0019, free_len * 0.2);
			auto climb = [&](double d) { return d <= 0.0 ? 0.0 : (d < bow ? 0.5 * g * d * d / bow : g * (d - 0.5 * bow)); };
			const double da = climb(c[i] - a.radius - 8.0), db = climb(c[n - 1] - c[i] - b.radius - 8.0);
			const double lo = std::max(a.y - da, b.y - db), hi = std::max(lo, std::min(a.y + da, b.y + db));
			y[i] = std::clamp(below[i] + std::min((above[i] - below[i]) * 0.5, stand), lo, hi);
		}
	};
	// As gentle as the country allows: steeper only where the road would leave the land.
	const std::vector<double> want = yv;
	while (true) {
		yv = want;
		limit(yv, gmax);
		for (int pass = 0; pass < 10; pass++) {
			for (size_t i = 0; i < n; i++) {
				yv[i] += (want[i] - yv[i]) * 0.5;
			}
			limit(yv, gmax);
		}
		double most = 0.0;
		for (size_t i = 0; i < n; i++) {
			most = std::max(most, std::fabs(yv[i] - want[i]));
		}
		if (most < 9.0 || gmax >= gtop) {
			break;
		}
		gmax = std::min(gmax * 1.25, gtop);
	}

	// The limits above leave sharp changes of slope where they take hold. Ease
	// them away, then settle gently onto the level of the junction at each end.
	// The more the slope changes at a crest, the longer it takes to go over it.
	const double curve = road->cls == 2 ? 0.0032 : 0.0021;
	for (int pass = 0; pass < 20; pass++) {
		double sharp = 0.0;
		for (size_t i = 1; pass >= 4 && i + 1 < n; i++) {
			sharp = std::max(sharp, std::fabs(yv[i - 1] - 2.0 * yv[i] + yv[i + 1]) / (ROAD_STEP * ROAD_STEP));
		}
		if (pass >= 4 && sharp < curve) {
			break;
		}
		for (size_t i = 0; i < n; i++) {
			double sum = 0.0, wsum = 0.0;
			for (int k = -5; k <= 5; k++) {
				int64_t j = std::clamp<int64_t>((int64_t)i + k, 0, (int64_t)n - 1);
				double w = 6.0 - std::fabs((double)k);
				sum += yv[(size_t)j] * w;
				wsum += w;
			}
			tmp[i] = sum / wsum;
		}
		yv = tmp;
		if (pass < 17) {
			pin_ends(yv); // or the ends would drift off, and need a ramp back
		}
	}
	for (size_t i = 0; i < n; i++) {
		yv[i] = lerp((double)a.y, yv[i], smoothstep(a.radius + 3.0, a.radius + 60.0, s[i]));
		yv[i] = lerp((double)b.y, yv[i], smoothstep(b.radius + 3.0, b.radius + 60.0, road->length - s[i]));
	}

	std::vector<uint8_t> over_water, by_water;
	const std::vector<double> flat = yv;
	cross_water(*land, road->x, road->z, s, ground, road->half_width, yv, over_water, by_water);
	for (size_t i = 0; i < n; i++) {
		// The ramps up to a bridge end where a junction begins.
		yv[i] = lerp(flat[i], yv[i], smoothstep(a.radius + 10.0, a.radius + 44.0, s[i]) * smoothstep(b.radius + 10.0, b.radius + 44.0, road->length - s[i]));
	}
	bridge_motorways(*road, yv, s, wide, gmax);

	if (same_from > 0) {
		const size_t m = was->x.size(), last = n - same_to;
		const double d0 = was->y[same_from - 1] - yv[same_from - 1], d1 = was->y[m - same_to] - yv[last];
		for (size_t i = 0; i < n; i++) {
			if (i < same_from) {
				yv[i] = was->y[i];
			} else if (i >= last) {
				yv[i] = was->y[m - (n - i)];
			} else {
				yv[i] += d0 * (1.0 - smoothstep(0.0, 240.0, s[i] - s[same_from - 1])) + d1 * (1.0 - smoothstep(0.0, 240.0, s[last] - s[i]));
			}
		}
		for (const Crossing &c : road->crossings) {
			size_t i = 0;
			while (i + 2 < n && s[i + 1] < c.along) {
				i++;
			}
			if (c.over && yv[i] < laid_height(c, railed) + CLEAR - 0.1) {
				return std::make_unique<Road>(*was); // too low over a motorway now
			}
		}
	}

	// Where the road still leaves the land it goes over it on a viaduct or through it in a tunnel,
	// away from settlements, never on a bank or in a cutting as high as a tower.
	auto open_country = [&](size_t i) {
		const double wx = pts[i].x - a.x, wz = pts[i].z - a.z;
		return s[i] > std::max(a.radius + 45.0, town_a * 1.05) && road->length - s[i] > std::max(b.radius + 45.0, town_b * 1.05) && std::fabs(wx * lz - wz * lx) < 1500.0;
	};
	auto leaves_land = [&](double sign, double least, size_t few, std::vector<uint8_t> &mark) {
		for (size_t i = 0; i < n; i++) {
			size_t j = i;
			double top = 0.0;
			while (j < n && sign * (yv[j] - ground[j]) > least && open_country(j)) {
				top = std::max(top, sign * (yv[j] - ground[j]));
				j++;
			}
			if (j - i >= few && worth_building(road->cls, sign > 0.0, top, (double)(j - i) * ROAD_STEP)) {
				std::fill(mark.begin() + (int64_t)i, mark.begin() + (int64_t)j, 1);
			}
			i = j;
		}
	};
	std::vector<uint8_t> high_up(n, 0);
	leaves_land(1.0, 6.0, 6, high_up);
	leaves_land(-1.0, TUNNEL_ROOF + 1.0, 12, under);
	for (size_t i = 0, last = n; i < n; i++) {
		if (!high_up[i]) {
			continue;
		}
		for (size_t k = last + 1; last < i && i - last < 10 && k < i; k++) {
			high_up[k] = high_up[k] || ground[k] < yv[k] - 1.5; // one viaduct, not two
		}
		last = i;
	}

	// --- Banking from curvature, bridges, and how far the ground drops at each side.
	double v = road->speed_limit / 3.6;
	std::vector<double> curv(n, 0.0);
	for (size_t i = 1; i + 1 < n; i++) {
		double ax = pts[i].x - pts[i - 1].x, az = pts[i].z - pts[i - 1].z;
		double bx = pts[i + 1].x - pts[i].x, bz = pts[i + 1].z - pts[i].z;
		double la = std::sqrt(ax * ax + az * az), lb = std::sqrt(bx * bx + bz * bz);
		if (la < 1e-6 || lb < 1e-6) {
			continue;
		}
		double cross = (ax * bz - az * bx) / (la * lb);
		curv[i] = cross / (0.5 * (la + lb)); // positive when turning right
	}
	for (size_t i = 0; i < n; i++) {
		double sum = 0.0;
		int cnt = 0;
		for (int k = -4; k <= 4; k++) {
			int64_t j = (int64_t)i + k;
			if (j >= 0 && j < (int64_t)n) {
				sum += curv[(size_t)j];
				cnt++;
			}
		}
		double c = sum / cnt;
		double bank = -std::clamp(c * v * v / 9.81 * 0.4, -0.06, 0.06);
		double taper = std::min(smoothstep(a.radius + 6.0, a.radius + 50.0, s[i]), smoothstep(b.radius + 6.0, b.radius + 50.0, road->length - s[i]));
		road->bank[i] = (float)(bank * taper);
		road->y[i] = (float)yv[i];
		size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : n - 1;
		double dx = pts[i1].x - pts[i0].x, dz = pts[i1].z - pts[i0].z;
		double dl = std::sqrt(dx * dx + dz * dz) + 1e-9;
		double rx = -dz / dl, rz = dx / dl; // right of travel
		double off = road->half_width + 7.0;
		road->drop_r[i] = (float)(base_height(pts[i].x + rx * off, pts[i].z + rz * off) - yv[i]);
		road->drop_l[i] = (float)(base_height(pts[i].x - rx * off, pts[i].z - rz * off) - yv[i]);
		road->bridge[i] = (over_water[i] || high_up[i] || (ground[i] < 0.6 && yv[i] - ground[i] > 1.6)) ? 1 : 0;
	}
	for (const Crossing &c : road->crossings) {
		if (!c.over) {
			continue;
		}
		const std::shared_ptr<const Motorway> m = laid_motorway(c.si, c.sj, c.dir);
		const double reach = (m->edge() + m->shoulder + 9.0 + road->half_width * 0.6) / c.sine;
		for (size_t i = 0; i < n; i++) {
			if (std::fabs(s[i] - c.along) < reach) {
				road->bridge[i] = 1;
			}
		}
	}
	// Tunnels: wherever the bored stretch has enough ground over it, all across.
	road->tunnel.assign(n, 0);
	road->inside.assign(n, 0.0f);
	for (size_t i = 0; i < n; i++) {
		auto deep = [&](size_t k) {
			if (!under[k]) {
				return false;
			}
			size_t k0 = k > 0 ? k - 1 : 0, k1 = k + 1 < n ? k + 1 : n - 1;
			double dx = pts[k1].x - pts[k0].x, dz = pts[k1].z - pts[k0].z;
			double dl = std::sqrt(dx * dx + dz * dz) + 1e-9;
			for (double off : { -7.0, 0.0, 7.0 }) {
				if (base_height(pts[k].x - dz / dl * off, pts[k].z + dx / dl * off) - yv[k] < TUNNEL_ROOF + 0.6) {
					return false;
				}
			}
			return true;
		};
		if (!deep(i)) {
			continue;
		}
		size_t j = i;
		while (j + 1 < n && deep(j + 1)) {
			j++;
		}
		if (j - i >= 10) {
			for (size_t k = i; k <= j; k++) {
				road->tunnel[k] = 1;
				road->inside[k] = (float)std::min(s[k] - s[i], s[j] - s[k]);
				road->drop_l[k] = road->drop_r[k] = 0.0f;
			}
		}
		i = j;
	}
	{
		std::vector<float> soft(n);
		for (int pass = 0; pass < 10; pass++) { // from one bend into the next it tips over gently
			for (size_t i = 0; i < n; i++) {
				size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : n - 1;
				soft[i] = road->bank[i0] * 0.25f + road->bank[i] * 0.5f + road->bank[i1] * 0.25f;
			}
			road->bank = soft;
		}
	}
	road->built.assign(n, 0);
	road->extra.assign(n, 0.0f);
	return road;
}

// Here and there a farm in open country, with level ground beside the road.
void WorldGen::add_farms(Road &r) const {
	Road *road = &r;
	const size_t n = road->x.size();
	std::vector<double> s(n, 0.0);
	for (size_t i = 1; i < n; i++) {
		s[i] = s[i - 1] + std::hypot(road->x[i] - road->x[i - 1], road->z[i] - road->z[i - 1]);
	}
	const size_t SLOT = 70;
	for (size_t k = 0; (k + 1) * SLOT < n; k++) {
		uint64_t hsh = hash_combine(seed, (uint64_t)(road->ci * 8 + road->dir), (uint64_t)road->cj, 900 + k);
		if ((double)(hsh & 0xffff) / 65536.0 > 0.3) {
			continue;
		}
		size_t c = k * SLOT + 20 + (size_t)((hsh >> 16) % 30);
		if (c < 8 || c + 8 >= n || s[c] < 180.0 || road->length - s[c] < 180.0 || road->y[c] < 3.0) {
			continue;
		}
		if (std::fabs(road->drop_l[c]) > 3.0 || std::fabs(road->drop_r[c]) > 3.0) {
			continue;
		}
		bool clear = true;
		for (size_t i = c - 8; i <= c + 8; i++) {
			if (road->bridge[i] || road->built[i] != 0 || road->extra[i] > 0.0f) {
				clear = false;
			}
		}
		clear = clear && !too_wet(*land, road->x[c], road->z[c], road->y[c], 70.0);
		if (!clear) {
			continue;
		}
		for (size_t i = c - 8; i <= c + 8; i++) {
			double off = std::fabs((double)i - (double)c);
			road->extra[i] = (float)(16.0 * (1.0 - smoothstep(4.0, 8.0, off)));
			if (off <= 4.0) {
				road->built[i] = 4;
			}
		}
	}
}

// Makes every road that could come within "reach" beyond its own margin of a box.
void WorldGen::ensure_roads(double minx, double minz, double maxx, double maxz, double reach) {
	int64_t i0 = ifloor((minx - reach) / CELL) - 1, i1 = ifloor((maxx + reach) / CELL);
	int64_t j0 = ifloor((minz - reach) / CELL) - 1, j1 = ifloor((maxz + reach) / CELL) + 1;
	for (int64_t cj = j0; cj <= j1; cj++) {
		for (int64_t ci = i0; ci <= i1; ci++) {
			ensure_cell_locked_free(ci, cj);
		}
	}
}

// Whether the roads of a cell are known, so that asking for them costs nothing.
bool WorldGen::has_cell(int64_t ci, int64_t cj) const {
	std::shared_lock<QuickLock> lock(mtx);
	return cells.count(key(ci, cj)) != 0;
}

// The same for everything that ensure_region would see to round a place. For the main thread, which must not wait.
bool WorldGen::ready_around(double x, double z, double r) const {
	const double reach = r + ROAD_MARGIN + 420.0;
	std::shared_lock<QuickLock> lock(mtx);
	for (int64_t cj = ifloor((z - reach) / CELL) - 1; cj <= ifloor((z + reach) / CELL) + 1; cj++) {
		for (int64_t ci = ifloor((x - reach) / CELL) - 1; ci <= ifloor((x + reach) / CELL); ci++) {
			if (settled.count(key(ci, cj)) == 0) {
				return false;
			}
		}
	}
	return true;
}

void WorldGen::ensure_region(double minx, double minz, double maxx, double maxz) {
	// An airfield, quarry or circuit lies up to 310 m to the side of its road and shapes the ground 95 m further.
	const double reach = ROAD_MARGIN + 420.0;
	int64_t i0 = ifloor((minx - reach) / CELL) - 1, i1 = ifloor((maxx + reach) / CELL);
	int64_t j0 = ifloor((minz - reach) / CELL) - 1, j1 = ifloor((maxz + reach) / CELL) + 1;
	{
		std::shared_lock<QuickLock> lock(mtx);
		bool ready = true;
		for (int64_t cj = j0; cj <= j1 && ready; cj++) {
			for (int64_t ci = i0; ci <= i1 && ready; ci++) {
				ready = settled.count(key(ci, cj)) != 0;
			}
		}
		if (ready) {
			return;
		}
	}
	for (int64_t cj = j0; cj <= j1; cj++) {
		for (int64_t ci = i0; ci <= i1; ci++) {
			settle_cell(ci, cj);
		}
	}
}

static inline int max_built(uint8_t a, uint8_t b) {
	return a > b ? a : b;
}

// Rises steeply as a road's claim on the ground approaches 1, so the ground
// meets the edge of each road's own surface without a step.
static inline double road_share(double q) {
	return q * q * q / (1.02 - q);
}

void WorldGen::road_query(double x, double z, double base, double widen, RoadHit &hit) const {
	const int MAXR = 6;
	const Road *rds[MAXR];
	double rw[MAXR], rt[MAXR], rd[MAXR], rq[MAXR];
	bool rcore[MAXR];
	double under_deck = INFINITY; // as high as the ground may be here, under the deck of a bridge
	double under_road = INFINITY; // and under every road close by, whichever of them shapes it
	double under_rail = INFINITY; // the same for a railway, except on the roads that cross it
	int nr = 0;
	const double natural = base;
	place_query(x, z, natural, widen, hit, base);
	uint64_t bk = key(ifloor(x / BUCKET), ifloor(z / BUCKET));
	auto it = buckets.find(bk);
	if (it != buckets.end()) {
		for (const SegRef &sr : it->second) {
			const Road *r = sr.road;
			int i = sr.idx;
			double ax = r->x[i], az = r->z[i];
			double bx = r->x[i + 1] - ax, bz = r->z[i + 1] - az;
			double len2 = bx * bx + bz * bz;
			double t = len2 > 1e-9 ? clamp01(((x - ax) * bx + (z - az) * bz) / len2) : 0.0;
			double px = ax + bx * t, pz = az + bz * t;
			double dx = x - px, dz = z - pz;
			double d = std::sqrt(dx * dx + dz * dz);
			// Beside this very piece, not past its end: there the next one counts, higher or lower up the hill.
			const double run = len2 > 1e-9 ? ((x - ax) * bx + (z - az) * bz) / len2 : 0.0;
			const bool abreast = run > -0.15 && run < 1.15;
			double ex = lerp((double)r->extra[i], (double)r->extra[i + 1], t);
			double reach = r->in_town ? r->wide() + 13.5 + widen : r->firm() + 1.5 + 64.0 + widen * 2.0 + ex;
			if (d > reach) {
				continue;
			}
			double len = std::sqrt(len2) + 1e-9;
			double lat = (dx * (-bz) + dz * bx) / len; // positive on the right
			double yr = lerp(r->y[i], r->y[i + 1], t);
			double bank = lerp(r->bank[i], r->bank[i + 1], t);
			bool bridge = r->bridge[i] || r->bridge[i + 1];
			// On the surface of a road it is the road that counts, not the railway it crosses.
			const bool rail = r->kind == RAIL, was = hit.road && hit.road->kind == RAIL;
			const bool first = rail == was || !hit.road ? d - r->firm() < hit.beyond : (rail ? d < hit.dist && hit.dist > hit.road->firm() + 1.0 : d < hit.dist || d <= r->firm() + 1.0);
			if (first) {
				hit.beyond = d - r->firm();
				hit.dist = d;
				hit.lateral = lat;
				hit.road = r;
				hit.along = (double)i + t;
				hit.on_bridge = bridge;
				under_deck = bridge && d <= r->half_width + 1.6 + widen ? yr + bank * lat - 0.3 : INFINITY;
				hit.extra = ex;
				hit.built = std::max(r->built[i], r->built[i + 1]);
				hit.inside = -1.0;
				if (r->tunnel[i] && r->tunnel[i + 1]) {
					hit.inside = lerp(r->inside[i], r->inside[i + 1], t);
					hit.tunnel_y = yr + bank * lat - 0.12;
				}
				hit.portal = 0;
				if (d < r->half_width + TUNNEL_SIDE + 3.5) {
					hit.portal = hit.inside >= 0.0 ? 2 : 1;
				}
			}
			bool bored = r->tunnel[i] && r->tunnel[i + 1];
			if (abreast && !bored && !bridge && r->in_town && d < r->half_width + r->park + 0.3) {
				under_road = std::min(under_road, yr + bank * lat - 0.05);
			}
			if (abreast && !bored && !bridge && rail && d < r->half_width + 2.3) {
				under_rail = yr - 0.04;
			} else if (abreast && !bored && !bridge && !r->in_town && d < r->firm() + (r->shoulder > 0.0 ? 2.9 : 2.3)) {
				// Beside a hard shoulder a little further: no triangle of the ground may lean in over it.
				under_road = std::min(under_road, yr + bank * std::clamp(lat, -r->firm(), r->firm()) - 0.04);
			}
			if (bridge && (yr + bank * lat - 1.0 >= base || r->bridge[i] > 1 || r->bridge[i + 1] > 1)) {
				continue; // bridges leave the ground alone, unless it stands higher than they are
			}
			if (!bored) {
				hit.verge = std::max(hit.verge, 1.0 - smoothstep(r->wide() + 0.2 + widen * 0.5, r->wide() + (r->in_town ? 1.5 : 5.0) + widen * 1.5, d));
			}
			double flat0 = (r->in_town ? r->wide() + 0.4 : r->firm() + 1.6) + widen;
			double flat = flat0 + ex;
			double lat_c = std::clamp(lat, -flat0, flat0);
			double target = yr + bank * lat_c - (bridge ? 1.0 : 0.12) - widen * 0.04;
			if (r->pave > 0.0) {
				// Low under the carriageway, and up to the level of the pavement at its far side.
				double kerb = r->half_width + r->park;
				target += 0.2 * smoothstep(kerb + 0.3, kerb + std::max(r->pave - 0.1, 0.5), d);
			}
			double blend = r->in_town ? std::clamp(std::fabs(target - base) * 2.2, 3.0, 11.0) : std::clamp(std::fabs(target - base) * 2.6, 6.0, 64.0) + widen;
			double w = d <= flat ? 1.0 : 1.0 - smoothstep(flat, flat + blend, d);
			if (bored) {
				// The cutting before a tunnel dies away beside its mouth, and there
				// is always a roof's thickness of ground over the bore itself.
				double fade = 1.0 - smoothstep(0.0, 18.0, lerp(r->inside[i], r->inside[i + 1], t));
				w *= fade;
				if (d < r->half_width + TUNNEL_SIDE + 3.5) {
					target = std::max(yr + TUNNEL_ROOF, lerp(base, target, w));
					w = 1.0;
				}
			}
			if (w <= 0.0) {
				continue;
			}
			// How strongly this road speaks for the ground here when another
			// road is close: fully on its own surface, less across its building
			// ground, least out on its earthworks.
			double edge_q = 1.0 - 0.5 * std::min(ex / 4.0, 1.0);
			double q = d <= flat0 ? 1.0 : (d <= flat ? 1.0 - (1.0 - edge_q) * (d - flat0) / std::max(ex, 1e-6) : edge_q * w);
			if (ex > 0.5 && max_built(r->built[i], r->built[i + 1]) >= 2 && max_built(r->built[i], r->built[i + 1]) <= 3) {
				// Towns and cities stand on worn ground, not meadow. (More than this is a field of mud beside the pavement.)
				hit.verge = std::max(hit.verge, 0.3 * (1.0 - smoothstep(flat - 2.0, flat + 3.0, d)));
			}
			int slot = -1;
			for (int q = 0; q < nr; q++) {
				if (rds[q] == r) {
					slot = q;
					break;
				}
			}
			if (slot < 0) {
				if (nr >= MAXR) {
					continue;
				}
				slot = nr++;
				rds[slot] = r;
				rd[slot] = 1e18;
			}
			// The nearest piece of a road sets the ground under it. (Taking the
			// strongest instead picks a neighbouring piece on slopes, whose
			// height is wrong by the gradient, and the ground shows through.)
			if (d < rd[slot]) {
				rd[slot] = d;
				rw[slot] = w;
				rt[slot] = target;
				rq[slot] = q;
				rcore[slot] = d <= flat0;
			}
		}
	}
	double wmax = 0.0, wsum = 0.0, tsum = 0.0;
	// Right under a road, that road alone sets the ground. Mixing in another
	// road that happens to pass close by at a different height would raise a
	// step across the carriageway.
	int owner = -1;
	for (int q = 0; q < nr; q++) {
		if (!rcore[q]) {
			continue;
		}
		// Where a railway goes over a road, or across it, the ground is the road's.
		const bool rail = rds[q]->kind == RAIL, was = owner >= 0 && rds[owner]->kind == RAIL;
		if (owner < 0 || (rail == was ? rd[q] - rds[q]->firm() < rd[owner] - rds[owner]->firm() : was)) {
			owner = q;
		}
	}
	for (int q = 0; q < nr; q++) {
		wmax = std::max(wmax, rw[q]);
		double w2 = road_share(rq[q]);
		if (owner >= 0) {
			w2 = q == owner ? 1.0 : 0.0;
		} else {
			// Beside one road the others come in gradually, or its edge would be a ledge.
			for (int p = 0; p < nr; p++) {
				if (p != q) {
					w2 *= std::max(smoothstep(0.0, 10.0, rd[p] - rds[p]->firm() - 1.6 - widen), 1e-6);
				}
			}
		}
		wsum += w2;
		tsum += w2 * rt[q];
	}
	if (owner < 0 || rds[owner]->kind == RAIL) {
		under_road = std::min(under_road, under_rail);
	}
	double beside = 1.0; // how far from any road's edge: a junction near by comes in gradually too
	for (int p = 0; p < nr; p++) {
		beside *= smoothstep(0.0, 10.0, rd[p] - (rds[p]->in_town ? rds[p]->wide() + 0.4 : rds[p]->firm() + 1.6) - widen);
	}
	auto nit = node_buckets.find(bk);
	if (nit != node_buckets.end()) {
		for (const NodeInfo *np : nit->second) {
			const NodeInfo &nd = *np;
			if (nd.control == town::MERGE) {
				continue; // no more than a mark on the road
			}
			double dx = x - nd.x, dz = z - nd.z;
			double d = std::sqrt(dx * dx + dz * dz);
			hit.verge = std::max(hit.verge, 1.0 - smoothstep(nd.core + 0.2 + widen * 0.5, nd.core + (nd.district > 0 ? 1.5 : 5.0) + widen * 1.5, d));
			double flat = nd.core + 1.5 + widen;
			double target = nd.level(x, z) - 0.12 - widen * 0.04;
			double blend = std::clamp(std::fabs(target - base) * 2.2, 6.0, (nd.k == 0 && nd.type == 0) || nd.outside ? 64.0 : 14.0) + widen;
			double w = d <= flat ? 1.0 : 1.0 - smoothstep(flat, flat + blend, d);
			if (d <= nd.core || (d <= nd.radius && hit.road && hit.dist <= hit.road->firm() + hit.road->park)) {
				hit.junction = true;
				if (d < hit.dist || hit.road == nullptr) {
					hit.dist = std::min(hit.dist, d);
				}
			}
			if (w >= 1.0) {
				// On the junction itself, it decides.
				wmax = 1.0;
				wsum = 1.0;
				tsum = target;
				owner = MAXR;
			} else if (w > 0.0 && owner < 0) {
				wmax = std::max(wmax, w);
				double w2 = road_share(w) * 4.0 * std::max(beside, smoothstep(0.85, 1.0, w));
				wsum += w2;
				tsum += w2 * target;
			} else if (w > 0.0) {
				wmax = std::max(wmax, w);
			}
		}
	}
	if (wsum > 0.0) {
		hit.weight = wmax;
		hit.target = tsum / wsum;
		if (hit.weight > 0.0 && owner != MAXR) {
			hit.weight *= dry_weight(*land, x, z, hit.dist - (hit.road ? hit.road->wide() : 0.0) - 2.0 - widen);
		}
	}
	under_deck = std::min(under_deck, hit.inside >= 0.0 || owner == MAXR ? INFINITY : under_road);
	if ((hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base) > under_deck) {
		// An embankment ends in a round heap, which on a slope would stand up through the deck.
		hit.weight = 1.0;
		hit.target = under_deck;
	}
	// Where streets meet, the ground of the blocks between them stays below the rounded corners.
	if (nit != node_buckets.end()) {
		for (const NodeInfo *np : nit->second) {
			const NodeInfo &nd = *np;
			const double dx = x - nd.x, dz = z - nd.z;
			if (nd.district == 0 || dx * dx + dz * dz > (nd.radius + 3.0) * (nd.radius + 3.0)) {
				continue;
			}
			double beyond = 1e9; // metres past the nearest pavement of a street
			for (int q = 0; q < nr; q++) {
				if (rds[q]->in_town) {
					beyond = std::min(beyond, rd[q] - rds[q]->wide());
				}
			}
			const double most = nd.level(x, z) - 0.12 - widen * 0.04 + 0.35 * std::max(beyond - 2.5, 0.0);
			if (beyond < 1e8 && (hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base) > most) {
				hit.weight = 1.0;
				hit.target = most;
			}
		}
	}
	if (base != natural) {
		// Put as one height and one weight against the natural ground.
		double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
		hit.weight = std::max(1.0 - (1.0 - hit.share) * (1.0 - hit.weight), 0.02);
		hit.target = natural + (h - natural) / hit.weight;
	}
	lot_ground(x, z, widen, owner >= 0, hit);
	site_query(x, z, natural, widen, owner >= 0, hit);
	if (hit.weight > 0.0 && lerp(natural, hit.target, hit.weight) > under_deck) {
		hit.weight = 1.0; // a place beside a bridge does not reach through its deck
		hit.target = under_deck;
	}
	town_ground(x, z, hit);
}

double WorldGen::height_nolock(double x, double z, double widen, RoadHit *out_hit) const {
	double base = base_height(x, z);
	RoadHit hit;
	road_query(x, z, base, widen, hit);
	if (out_hit) {
		*out_hit = hit;
	}
	return hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
}

double WorldGen::height(double x, double z) {
	ensure_region(x, z, x, z);
	std::shared_lock<QuickLock> lock(mtx);
	RoadHit hit;
	double h = height_nolock(x, z, 0.0, &hit);
	return hit.inside >= 0.0 && hit.dist < hit.road->half_width + TUNNEL_SIDE ? hit.tunnel_y : h;
}

PackedFloat32Array WorldGen::surface_at(double x, double z) {
	ensure_region(x, z, x, z);
	std::shared_lock<QuickLock> lock(mtx);
	Fields f;
	fields(x, z, f);
	double base = height_from_fields(x, z, f);
	RoadHit hit;
	road_query(x, z, base, 0.0, hit);
	double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
	const bool in_tunnel = hit.inside >= 0.0 && hit.dist < hit.road->half_width + TUNNEL_SIDE;
	if (in_tunnel) {
		h = hit.tunnel_y; // the floor, not the mountain over it
	}
	PackedFloat32Array out;
	out.resize(13);
	float *w = out.ptrw();
	w[11] = hit.site ? (float)hit.site_out : 1e6f;
	w[12] = hit.site ? (float)hit.site->kind : 0.0f;
	w[10] = in_tunnel ? (float)hit.inside : -1.0f;
	int surf = SURF_GRASS;
	float road_cls = -1.0f, lateral = 0.0f, half_width = 0.0f, limit = 0.0f;
	bool on_road = false;
	if (hit.junction) {
		on_road = true;
		surf = SURF_ASPHALT;
		road_cls = 1.0f;
		half_width = 12.0f;
		limit = 50.0f;
	} else if (hit.road && hit.road->kind == RAIL) {
		on_road = hit.dist < hit.road->half_width;
		surf = SURF_GRAVEL;
	} else if (hit.road && hit.dist <= hit.road->firm() + hit.road->park) {
		on_road = true;
		surf = hit.road->cls == 2 && !hit.road->in_town ? SURF_GRAVEL : SURF_ASPHALT;
	} else if (hit.road && hit.road->pave > 0.0 && hit.dist <= hit.road->wide()) {
		on_road = true; // the pavement
		surf = SURF_ASPHALT;
	}
	if (hit.road && hit.road->kind != RAIL) {
		road_cls = (float)hit.road->cls;
		lateral = (float)hit.lateral;
		half_width = (float)hit.road->half_width;
		limit = hit.road->speed_limit;
	}
	if (!on_road) {
		double hx = base_height(x + 1.5, z), hz = base_height(x, z + 1.5);
		double nx = base - hx, nz = base - hz;
		double ny = 1.5 / std::sqrt(nx * nx + nz * nz + 2.25);
		float rock, sand, snow, dirt;
		splat(x, z, h, ny, f, rock, sand, snow, dirt);
		if (hit.site && hit.site_out < 0.5 && (hit.paved_out < 0.0 || hit.site->kind == 2)) {
			surf = hit.site->kind == 2 || (hit.site->kind >= 10 && hit.site->kind != 15) ? SURF_GRAVEL : SURF_ASPHALT;
		} else if (!std::isnan(land->water_level(x, z, h))) {
			surf = SURF_WATER;
		} else if (snow > 0.5f) {
			surf = SURF_SNOW;
		} else if (rock > 0.55f) {
			surf = SURF_ROCK;
		} else if (sand > 0.5f) {
			surf = SURF_SAND;
		} else if (dirt > 0.45f || (hit.road && hit.dist < hit.road->firm() + 1.4)) {
			surf = hit.road && hit.road->cls != 2 && hit.dist < hit.road->firm() + 1.4 ? SURF_GRAVEL : SURF_DIRT;
		}
	}
	w[0] = (float)surf;
	w[1] = road_cls;
	w[2] = lateral;
	w[3] = half_width;
	w[4] = hit.road ? (float)hit.dist : 1e6f;
	w[5] = limit;
	w[6] = (float)h;
	w[7] = hit.on_bridge ? 1.0f : 0.0f;
	w[8] = (float)hit.built;
	w[9] = (float)hit.extra;
	return out;
}

// ---------------------------------------------------------------------------
// Data for the game: nodes, roads, meshes
// ---------------------------------------------------------------------------

Dictionary WorldGen::get_road(int64_t ci, int64_t cj, int64_t dir) {
	Dictionary d;
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	const Road *r = find_road(ci, cj, dir);
	if (!r) {
		d["exists"] = false;
		return d;
	}
	size_t n = r->x.size();
	PackedFloat64Array pts;
	pts.resize((int64_t)n * 2);
	PackedFloat32Array ys, banks, dl, dr;
	ys.resize((int64_t)n);
	banks.resize((int64_t)n);
	dl.resize((int64_t)n);
	dr.resize((int64_t)n);
	PackedByteArray br, bu, tu;
	tu.resize((int64_t)n);
	br.resize((int64_t)n);
	bu.resize((int64_t)n);
	double *pw = pts.ptrw();
	for (size_t i = 0; i < n; i++) {
		pw[i * 2] = r->x[i];
		pw[i * 2 + 1] = r->z[i];
		ys.set((int64_t)i, r->y[i]);
		banks.set((int64_t)i, r->bank[i]);
		dl.set((int64_t)i, r->drop_l[i]);
		dr.set((int64_t)i, r->drop_r[i]);
		br.set((int64_t)i, r->bridge[i] ? 1 : 0);
		bu.set((int64_t)i, r->built[i]);
		tu.set((int64_t)i, r->tunnel[i]);
	}
	d["exists"] = true;
	d["cls"] = r->cls;
	d["half_width"] = r->half_width;
	d["speed_limit"] = r->speed_limit;
	d["town_a"] = r->town_a;
	d["town_b"] = r->town_b;
	d["length"] = r->length;
	d["tightest"] = r->tightest; // below 14 m or so no bus and no lorry with a trailer gets round in its lane
	d["points"] = pts;
	d["y"] = ys;
	d["bank"] = banks;
	d["drop_l"] = dl;
	d["drop_r"] = dr;
	d["bridge"] = br;
	d["built"] = bu;
	d["tunnel"] = tu;
	d["a_radius"] = std::max((double)r->a.radius, r->a.dead_end ? 0.0 : mouth_at(*r, true));
	d["b_radius"] = std::max((double)r->b.radius, r->b.dead_end ? 0.0 : mouth_at(*r, false));
	// The village, town or city that each end lies in, be it only on its edge.
	auto kind_at = [&](const NodeInfo &n) {
		if (n.type != 0 || n.district < 1) {
			return n.type;
		}
		return n.k >= PER_PLACE ? 1 : place_at(n.ci, n.cj).type;
	};
	d["a_type"] = kind_at(r->a);
	d["b_type"] = kind_at(r->b);
	d["a_district"] = r->a.district; // 0 where that end is in open country
	d["b_district"] = r->b.district;
	d["a_node"] = Vector3i((int32_t)r->a.ci, (int32_t)r->a.cj, r->a.k);
	d["b_node"] = Vector3i((int32_t)r->b.ci, (int32_t)r->b.cj, r->b.k);
	d["kind"] = r->kind;
	d["lanes"] = r->lanes;
	d["lane_width"] = r->lane_width;
	d["one_way"] = r->one_way;
	d["median"] = r->median;
	d["pave"] = r->pave;
	d["park"] = r->park;
	d["name"] = "";
	d["name_id"] = r->name;
	d["to_cell"] = Vector2i((int32_t)r->to_ci, (int32_t)r->to_cj);
	d["from_cell"] = Vector2i((int32_t)r->from_ci, (int32_t)r->from_cj);
	d["shoulder"] = r->shoulder;
	// Of motorways and slip roads: how far the paving reaches to each side at every point,
	// and where it lies against another road's.
	if (r->right.size() == r->x.size()) {
		PackedFloat32Array left, right;
		PackedByteArray beside;
		left.resize((int64_t)r->x.size());
		right.resize((int64_t)r->x.size());
		beside.resize((int64_t)r->x.size());
		for (size_t i = 0; i < r->x.size(); i++) {
			left.ptrw()[i] = r->left[i];
			right.ptrw()[i] = r->right[i];
			beside.ptrw()[i] = i < r->beside.size() ? r->beside[i] : 0;
		}
		d["left"] = left;
		d["right"] = right;
		d["beside"] = beside;
	}
	d["rank"] = r->rank;
	d["in_town"] = r->in_town;
	if (!r->crosses.empty()) {
		d["rail_crosses"] = cross_dicts(*r);
	}
	d["district"] = r->district;
	return d;
}

WorldGen::CurvePoint WorldGen::road_curve(const Road &r, double f) {
	int64_t n = (int64_t)r.x.size();
	f = std::clamp(f, 0.0, (double)(n - 1));
	int64_t i = std::min<int64_t>((int64_t)f, n - 2);
	double t = f - (double)i;
	int64_t h = i > 0 ? i - 1 : 0, k = i + 2 < n ? i + 2 : n - 1;
	double t2 = t * t, t3 = t2 * t;
	double w0 = -0.5 * t + t2 - 0.5 * t3, w1 = 1.0 - 2.5 * t2 + 1.5 * t3, w2 = 0.5 * t + 2.0 * t2 - 1.5 * t3, w3 = -0.5 * t2 + 0.5 * t3;
	double d0 = -0.5 + 2.0 * t - 1.5 * t2, d1 = -5.0 * t + 4.5 * t2, d2 = 0.5 + 4.0 * t - 4.5 * t2, d3 = -t + 1.5 * t2;
	CurvePoint c;
	c.x = r.x[h] * w0 + r.x[i] * w1 + r.x[i + 1] * w2 + r.x[k] * w3;
	c.z = r.z[h] * w0 + r.z[i] * w1 + r.z[i + 1] * w2 + r.z[k] * w3;
	c.y = r.y[h] * w0 + r.y[i] * w1 + r.y[i + 1] * w2 + r.y[k] * w3;
	c.bank = r.bank[h] * w0 + r.bank[i] * w1 + r.bank[i + 1] * w2 + r.bank[k] * w3;
	double dx = r.x[h] * d0 + r.x[i] * d1 + r.x[i + 1] * d2 + r.x[k] * d3;
	double dz = r.z[h] * d0 + r.z[i] * d1 + r.z[i + 1] * d2 + r.z[k] * d3;
	double dy = r.y[h] * d0 + r.y[i] * d1 + r.y[i + 1] * d2 + r.y[k] * d3;
	double len = std::sqrt(dx * dx + dz * dz) + 1e-9;
	c.tx = dx / len;
	c.tz = dz / len;
	c.grade = dy / len;
	return c;
}

Dictionary WorldGen::build_road_section(int64_t ci, int64_t cj, int64_t dir, int64_t i0, int64_t i1, int64_t stride) {
	Dictionary out;
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	const Road *r = find_road(ci, cj, dir);
	if (!r) {
		return out;
	}
	int64_t n = (int64_t)r->x.size();
	i0 = std::clamp<int64_t>(i0, 0, n - 1);
	i1 = std::clamp<int64_t>(i1, 0, n - 1);
	stride = std::max<int64_t>(stride, 1);
	if (i1 <= i0) {
		return out;
	}
	// Distance along the road, for texture mapping and marking fade.
	std::vector<double> s((size_t)n, 0.0);
	for (int64_t i = 1; i < n; i++) {
		double dx = r->x[i] - r->x[i - 1], dz = r->z[i] - r->z[i - 1];
		s[i] = s[i - 1] + std::sqrt(dx * dx + dz * dz);
	}
	// The road begins and ends where the surface of a junction takes over.
	const double m0 = mouth_at(*r, true), m1 = r->length - mouth_at(*r, false);
	auto index_at = [&](double d) {
		int64_t i = 0;
		while (i + 2 < n && s[i + 1] < d) {
			i++;
		}
		return (double)i + clamp01((d - s[i]) / std::max(s[i + 1] - s[i], 1e-6));
	};
	const double f0 = std::max((double)i0, index_at(m0)), f1 = std::min((double)i1, index_at(m1));
	if (f1 - f0 < 0.02) {
		return out;
	}
	// Close by, a row every two metres along a smooth curve, so neither the eye
	// nor a wheel at speed can tell where one piece ends and the next begins.
	const int FINE = 3;
	const bool solid = stride == 1;
	std::vector<double> at;
	if (solid) {
		const int64_t parts = std::max<int64_t>(1, (int64_t)std::ceil((f1 - f0) * FINE - 1e-6));
		for (int64_t k = 0; k <= parts; k++) {
			at.push_back(lerp(f0, f1, (double)k / (double)parts));
		}
	} else {
		at.push_back(f0);
		for (int64_t i = i0 + stride; i < i1; i += stride) {
			if ((double)i > f0 + 0.3 && (double)i < f1 - 0.3) {
				at.push_back((double)i);
			}
		}
		at.push_back(f1);
	}
	double ox = r->x[i0], oz = r->z[i0];
	const double hw = r->half_width;
	// Motorways and slip roads have paving of their own width at every point.
	const bool fast = r->kind == 2 || r->kind == 3;
	const int COLS = r->kind == 2 ? 11 : 9;
	const double plain[9] = { -(hw + 1.6), -(hw + 0.4), -hw, -hw * 0.5, 0.0, hw * 0.5, hw, hw + 0.4, hw + 1.6 };
	const double plain_dy[9] = { -0.24, -0.035, 0.0, 0.0, 0.0, 0.0, 0.0, -0.035, -0.24 };
	const double plain_tilt[9] = { 0.17, 0.12, 0.0, 0.0, 0.0, 0.0, 0.0, -0.12, -0.17 };
	struct Column {
		double lat, dy, tilt;
		bool paved;
	};
	std::vector<Column> across((size_t)COLS);
	auto lay = [&](double f) {
		if (!fast) {
			for (int c = 0; c < 9; c++) {
				across[(size_t)c] = { plain[c], plain_dy[c], plain_tilt[c], c > 1 && c < 7 };
			}
			return;
		}
		const size_t i = (size_t)std::min<int64_t>((int64_t)f, n - 2);
		const double t = f - (double)i;
		const double left = lerp((double)r->left[i], (double)r->left[i + 1], t), right = lerp((double)r->right[i], (double)r->right[i + 1], t);
		// Where another road's paving lies against it there is no verge.
		const double vl = r->kind == 3 ? lerp((double)r->verge_l[i], (double)r->verge_l[i + 1], t) / 1.6 : 1.0;
		const bool shut = vl < 0.03;
		const double vr = 1.0;
		int c = 0;
		across[(size_t)c++] = { -(left + 1.6 * vl), -0.24 * vl, 0.17 * vl, shut };
		across[(size_t)c++] = { -(left + 0.4 * vl), -0.035 * vl, 0.12 * vl, shut };
		across[(size_t)c++] = { -left, 0.0, 0.0, true };
		if (r->kind == 2) {
			const double m = r->median * 0.5;
			for (double l : { -std::min(hw, left), -m, 0.0, m, std::min(hw, right) }) {
				across[(size_t)c++] = { l, 0.0, 0.0, true };
			}
		} else {
			for (double u : { 0.25, 0.5, 0.75 }) {
				across[(size_t)c++] = { lerp(-left, right, u), 0.0, 0.0, true };
			}
		}
		across[(size_t)c++] = { right, 0.0, 0.0, true };
		across[(size_t)c++] = { right + 0.4 * vr, -0.035 * vr, -0.12 * vr, false };
		across[(size_t)c++] = { right + 1.6 * vr, -0.24 * vr, -0.17 * vr, false };
	};
	auto corner = [&](const CurvePoint &c, int col) {
		const Column &q = across[(size_t)col];
		return Vector3((float)(c.x - c.tz * q.lat - ox), (float)(c.y + c.bank * q.lat + q.dy), (float)(c.z + c.tx * q.lat - oz));
	};
	PackedFloat32Array custom;
	if (fast) {
		custom.resize((int64_t)at.size() * COLS * 4);
	}
	PackedVector3Array verts, norms;
	PackedVector2Array uvs, uv2s;
	PackedColorArray cols;
	PackedInt32Array inds;
	int64_t rows = (int64_t)at.size();
	verts.resize(rows * COLS);
	norms.resize(rows * COLS);
	uvs.resize(rows * COLS);
	uv2s.resize(rows * COLS);
	cols.resize(rows * COLS);
	inds.resize((rows - 1) * (COLS - 1) * 6);
	Vector3 *vw = verts.ptrw();
	Vector3 *nw = norms.ptrw();
	Vector2 *uw = uvs.ptrw();
	Vector2 *u2w = uv2s.ptrw();
	Color *cw = cols.ptrw();
	int32_t *iw = inds.ptrw();
	for (int64_t row = 0; row < rows; row++) {
		double f = at[(size_t)row];
		int64_t i = std::min<int64_t>((int64_t)f, n - 2);
		CurvePoint c = road_curve(*r, f);
		lay(f);
		double along = lerp(s[i], s[i + 1], f - (double)i);
		int64_t near_i = std::min<int64_t>((int64_t)std::lround(f), n - 1);
		double end_fade = std::min(smoothstep(r->a.radius, r->a.radius + 14.0, along), smoothstep(r->b.radius, r->b.radius + 14.0, r->length - along));
		Vector3 tangent((float)c.tx, (float)c.grade, (float)c.tz);
		// Streets in towns and cities are surfaced even where the road beyond is a track.
		bool street = r->built[near_i] >= 2 && r->built[near_i] <= 3;
		for (int col = 0; col < COLS; col++) {
			int64_t vi = row * COLS + col;
			vw[vi] = corner(c, col);
			const Column &q = across[(size_t)col];
			Vector3 side((float)-c.tz, (float)(c.bank + q.tilt), (float)c.tx);
			Vector3 nrm = side.cross(tangent).normalized();
			nw[vi] = nrm.y < 0.0f ? -nrm : nrm;
			uw[vi] = Vector2((float)q.lat, (float)along);
			u2w[vi] = Vector2((float)hw, (r->cls == 2 && street) ? 1.0f : (float)r->cls);
			cw[vi] = Color((float)end_fade, r->bridge[near_i] ? 1.0f : 0.0f, street ? 1.0f : 0.0f, 1.0f - (float)smoothstep(-1.0, 16.0, r->inside[near_i] - (r->tunnel[near_i] ? 0.0f : 1.0f)));
			if (fast) {
				// How it is painted: see road.gdshader. A slip road's own edge on the side of the motorway goes in place of hw.
				const size_t ni = (size_t)near_i;
				cw[vi] = Color(1.0f, r->bridge[ni] ? 1.0f : 0.0f, q.paved ? 1.0f : 0.0f, cw[vi].a);
				if (r->kind == 3) {
					u2w[vi] = Vector2((float)hw, r->left[ni]);
				}
				float *fw = custom.ptrw() + vi * 4;
				fw[0] = (float)r->lanes;
				fw[1] = (float)r->lane_width;
				fw[2] = (float)r->median;
				fw[3] = r->kind == 2 ? -1.0f : (r->beside[ni] ? -3.0f : -2.0f);
			}
		}
	}
	int64_t ii = 0;
	for (int64_t row = 0; row + 1 < rows; row++) {
		for (int c = 0; c + 1 < COLS; c++) {
			int32_t a0 = (int32_t)(row * COLS + c), a1 = a0 + 1, b0 = a0 + COLS, b1 = b0 + 1;
			// Clockwise seen from above, which is the side that faces up.
			iw[ii++] = a0;
			iw[ii++] = b0;
			iw[ii++] = a1;
			iw[ii++] = a1;
			iw[ii++] = b0;
			iw[ii++] = b1;
		}
	}
	if (solid) {
		// The solid surface runs a little way into the pieces before and after, so
		// that nothing can slip down the seam between two of them.
		std::vector<double> rowsf(at);
		rowsf.front() = std::max(0.0, f0 - 0.06);
		rowsf.back() = std::min((double)(n - 1), f1 + 0.06);
		PackedVector3Array faces;
		faces.resize((rows - 1) * (COLS - 1) * 6);
		Vector3 *fw = faces.ptrw();
		int64_t fi = 0;
		std::vector<Vector3> prev(COLS), here(COLS);
		for (int64_t row = 0; row < rows; row++) {
			CurvePoint c = road_curve(*r, rowsf[(size_t)row]);
			lay(rowsf[(size_t)row]);
			for (int col = 0; col < COLS; col++) {
				here[(size_t)col] = corner(c, col);
			}
			for (int col = 0; row > 0 && col + 1 < COLS; col++) {
				fw[fi++] = prev[(size_t)col];
				fw[fi++] = here[(size_t)col];
				fw[fi++] = prev[(size_t)col + 1];
				fw[fi++] = prev[(size_t)col + 1];
				fw[fi++] = here[(size_t)col];
				fw[fi++] = here[(size_t)col + 1];
			}
			prev.swap(here);
		}
		out["faces"] = faces;
	}
	out["origin_x"] = ox;
	out["origin_z"] = oz;
	out["vertices"] = verts;
	out["normals"] = norms;
	out["uvs"] = uvs;
	out["uv2s"] = uv2s;
	out["colors"] = cols;
	out["indices"] = inds;
	if (fast) {
		out["custom"] = custom;
	}
	return out;
}

// The nearest long piece of motorway, as a road.
Dictionary WorldGen::motorway_spawn(double near_x, double near_z) {
	const int64_t c0 = ifloor(near_x / CELL), d0 = ifloor(near_z / CELL);
	for (int64_t ring = 0; ring <= 16; ring++) {
		for (int64_t cj = d0 - ring; cj <= d0 + ring; cj++) {
			for (int64_t ci = c0 - ring; ci <= c0 + ring; ci++) {
				if (std::max(std::llabs(ci - c0), std::llabs(cj - d0)) != ring || motorways_in((double)ci * CELL, (double)cj * CELL, (double)(ci + 1) * CELL, (double)(cj + 1) * CELL).empty()) {
					continue;
				}
				ensure_cell_locked_free(ci, cj);
				std::shared_lock<QuickLock> lock(mtx);
				auto it = cells.find(key(ci, cj));
				if (it == cells.end()) {
					continue;
				}
				for (const auto &r : it->second.roads) {
					if (r->kind == 2 && r->length > 1200.0) {
						Dictionary d;
						d["ci"] = ci;
						d["cj"] = cj;
						d["dir"] = r->dir;
						d["score"] = 1.0;
						return d;
					}
				}
			}
		}
	}
	return Dictionary();
}

Dictionary WorldGen::find_spawn(double near_x, double near_z, int64_t want_biome) {
	// want_biome: -1 any, 0 hills, 1 forest, 2 mountains, 3 desert, 4 coast, 5 farmland, 6 town, 7 city, 8 village, 12 a motorway
	static const int DI[4] = { 1, 0, 1, 1 };
	static const int DJ[4] = { 0, 1, 1, -1 };
	if (want_biome == 12) {
		return motorway_spawn(near_x, near_z);
	}
	if (want_biome < 6) {
		land->nearest_country(near_x, near_z, (int)want_biome, near_x, near_z); // it may be a long way off
	}
	int64_t c0 = ifloor(near_x / CELL), d0 = ifloor(near_z / CELL);
	Dictionary best;
	double best_score = -1e18;
	for (int ring = 0; ring <= 14; ring++) {
		for (int64_t cj = d0 - ring; cj <= d0 + ring; cj++) {
			for (int64_t ci = c0 - ring; ci <= c0 + ring; ci++) {
				if (std::max(std::llabs(ci - c0), std::llabs(cj - d0)) != ring) {
					continue;
				}
				NodeInfo n = place_at(ci, cj);
				if (!n.exists) {
					continue;
				}
				int dir = -1;
				for (int k = 0; k < 2; k++) {
					NodeInfo a, b;
					if (edge_exists(ci, cj, k, a, b)) {
						dir = k;
						break;
					}
				}
				if (dir < 0) {
					continue;
				}
				// Sample the middle of the road, which is what the player will see first.
				NodeInfo o = place_at(ci + DI[dir], cj + DJ[dir]);
				double mx = (n.x + o.x) * 0.5, mz = (n.z + o.z) * 0.5;
				Fields f;
				double gap, lake;
				double h = land->survey(mx, mz, f, gap, lake);
				double farm, hedge, tint;
				double trees = tree_density(seed, mx, mz, h, 1.0, f, farm, hedge, tint);
				double score = 0.0;
				switch (want_biome) {
					case 0:
						// Green rolling country, away from the sea, with some woodland but not all forest.
						score = (0.35 + 0.65 * f.hfield) * smoothstep(0.25, 0.6, f.inland) * (1.0 - f.mount) * (1.0 - f.desert) * (1.0 - farm) * smoothstep(-0.06, 0.12, f.moist) * (0.75 + trees * (1.0 - trees));
						break;
					case 1:
						score = trees * (1.0 - f.mount * 0.5);
						break;
					case 2:
						score = f.mount;
						break;
					case 3:
						score = f.desert;
						break;
					case 4:
						score = (1.0 - f.inland) * f.coast * (1.0 - f.desert * 0.5);
						break;
					case 5:
						score = farm;
						break;
					case 6:
						score = n.type >= 2 ? 1.0 : (n.type == 1 ? 0.4 : 0.0);
						break;
					case 7:
						score = n.type == 3 ? 1.0 : 0.0;
						break;
					case 8:
						score = n.type == 1 ? 1.0 : 0.0;
						break;
					default:
						score = (0.35 + 0.65 * f.hfield) * smoothstep(0.25, 0.6, f.inland) * (1.0 - f.mount) * (1.0 - f.desert) * (1.0 - farm) * smoothstep(-0.06, 0.12, f.moist) * (0.75 + trees * (1.0 - trees));
						break;
				}
				score -= (double)ring * 0.03;
				if (score > best_score) {
					best_score = score;
					best["ci"] = ci;
					best["cj"] = cj;
					best["dir"] = dir;
					best["score"] = score;
				}
			}
		}
		if (best_score > (want_biome < 0 ? 0.5 : 0.62) && ring >= 1) {
			break;
		}
	}
	return best;
}

// How the choice falls among roads that lie close together, or one above the other.
struct WorldGen::Wish {
	double y;
	double fx, fz; // the way the vehicle faces
};

// The closest road to a point within max_dist, with its direction there.
Dictionary WorldGen::pick_road(double x, double z, double max_dist, const Wish *wish) {
	Dictionary d;
	d["found"] = false;
	max_dist = std::min(std::max(max_dist, 1.0), 4000.0);
	ensure_region(x - max_dist, z - max_dist, x + max_dist, z + max_dist);
	std::shared_lock<QuickLock> lock(mtx);
	const double WIDEST = 17.0; // half of the widest road
	double best = max_dist, best_d = max_dist;
	const Road *br = nullptr;
	int bi = 0;
	double bt = 0.0;
	// Outwards ring by ring: every piece of road is at least in the squares that it lies in.
	const int64_t bx0 = ifloor(x / BUCKET), bz0 = ifloor(z / BUCKET);
	const int64_t rings = (int64_t)std::ceil(max_dist / BUCKET) + 1;
	for (int64_t ring = 0; ring <= rings; ring++) {
		if (ring > 1 && best < (double)(ring - 1) * BUCKET - WIDEST) {
			break;
		}
		for (int64_t bz = bz0 - ring; bz <= bz0 + ring; bz++) {
			const bool whole = bz == bz0 - ring || bz == bz0 + ring;
			for (int64_t bx = bx0 - ring; bx <= bx0 + ring; bx += whole || ring == 0 ? 1 : 2 * ring) {
				auto it = buckets.find(key(bx, bz));
				if (it == buckets.end()) {
					continue;
				}
				for (const SegRef &sr : it->second) {
					const Road *r = sr.road;
					if (r->kind == RAIL) {
						continue;
					}
					int i = sr.idx;
					double ax = r->x[i], az = r->z[i];
					double dx = r->x[i + 1] - ax, dz = r->z[i + 1] - az;
					double len2 = dx * dx + dz * dz + 1e-12;
					double t = clamp01(((x - ax) * dx + (z - az) * dz) / len2);
					double px = ax + dx * t - x, pz = az + dz * t - z;
					double dist = std::sqrt(px * px + pz * pz);
					if (dist > max_dist) {
						continue;
					}
					// Measured from the edge of the road, so that the outer lanes of a wide one belong to it.
					double far = dist - r->half_width;
					if (wish) {
						far += 4.0 * std::max(std::fabs(lerp((double)r->y[i], (double)r->y[i + 1], t) - wish->y) - 2.5, 0.0);
						const double along = (dx * wish->fx + dz * wish->fz) / std::sqrt(len2);
						far += (1.0 - std::fabs(along)) * (r->kind >= 2 ? 6.0 : 2.0);
					}
					if (far < best) {
						best = far;
						best_d = dist;
						br = r;
						bi = i;
						bt = t;
					}
				}
			}
		}
	}
	if (!br) {
		return d;
	}
	double ax = br->x[bi], az = br->z[bi];
	double dx = br->x[bi + 1] - ax, dz = br->z[bi + 1] - az;
	double len = std::sqrt(dx * dx + dz * dz) + 1e-9;
	double tx = dx / len, tz = dz / len;
	double px = ax + dx * bt, pz = az + dz * bt;
	d["found"] = true;
	d["ci"] = br->ci;
	d["cj"] = br->cj;
	d["dir"] = br->dir;
	d["key"] = Vector3i((int32_t)br->ci, (int32_t)br->cj, br->dir);
	d["index"] = bi;
	d["t"] = bt;
	d["x"] = px;
	d["z"] = pz;
	d["y"] = lerp((double)br->y[bi], (double)br->y[bi + 1], bt);
	d["bank"] = lerp((double)br->bank[bi], (double)br->bank[bi + 1], bt);
	d["tx"] = tx;
	d["tz"] = tz;
	// Positive to the right of the road's own direction of travel.
	d["lateral"] = (x - px) * -tz + (z - pz) * tx;
	d["dist"] = best_d;
	d["kind"] = br->kind;
	d["cls"] = br->cls;
	d["half_width"] = br->half_width;
	d["speed_limit"] = br->speed_limit;
	d["count"] = (int64_t)br->x.size();
	return d;
}

Dictionary WorldGen::nearest_road(double x, double z, double max_dist) {
	return pick_road(x, z, max_dist, nullptr);
}

// The road that a vehicle is on: of two that cross on a bridge the one at its height, and
// where a slip road runs beside a motorway the one it points along. at is a scene position.
Dictionary WorldGen::road_under(Vector3 at, Vector3 facing, double origin_x, double origin_z, double max_dist) {
	const double l = std::hypot((double)facing.x, (double)facing.z) + 1e-9;
	const Wish wish = { at.y, facing.x / l, facing.z / l };
	return pick_road(at.x + origin_x, at.z + origin_z, max_dist, &wish);
}

void WorldGen::_bind_methods() {
	ClassDB::bind_method(D_METHOD("road_under", "at", "facing", "origin_x", "origin_z", "max_dist"), &WorldGen::road_under);
	ClassDB::bind_method(D_METHOD("nearest_road", "x", "z", "max_dist"), &WorldGen::nearest_road);
	ClassDB::bind_method(D_METHOD("evict_far", "x", "z", "radius"), &WorldGen::evict_far);
	ClassDB::bind_method(D_METHOD("map_tile", "x", "z", "step", "steps"), &WorldGen::map_tile);
	ClassDB::bind_method(D_METHOD("set_seed", "seed"), &WorldGen::set_seed);
	ClassDB::bind_method(D_METHOD("get_seed"), &WorldGen::get_seed);
	ClassDB::bind_method(D_METHOD("set_hilliness", "value"), &WorldGen::set_hilliness);
	ClassDB::bind_method(D_METHOD("get_hilliness"), &WorldGen::get_hilliness);
	ClassDB::bind_method(D_METHOD("set_road_twist", "value"), &WorldGen::set_road_twist);
	ClassDB::bind_method(D_METHOD("get_road_twist"), &WorldGen::get_road_twist);
	ClassDB::bind_method(D_METHOD("base_height", "x", "z"), &WorldGen::base_height);
	ClassDB::bind_method(D_METHOD("height", "x", "z"), &WorldGen::height);
	ClassDB::bind_method(D_METHOD("biome_at", "x", "z"), &WorldGen::biome_at);
	ClassDB::bind_method(D_METHOD("surface_at", "x", "z"), &WorldGen::surface_at);
	ClassDB::bind_method(D_METHOD("has_cell", "ci", "cj"), &WorldGen::has_cell);
	ClassDB::bind_method(D_METHOD("ready_around", "x", "z", "reach"), &WorldGen::ready_around);
	ClassDB::bind_method(D_METHOD("motorways_ahead", "x", "z", "reach"), &WorldGen::motorways_ahead);
	ClassDB::bind_method(D_METHOD("drawn_heights", "at", "ox", "oz"), &WorldGen::drawn_heights);
	ClassDB::bind_method(D_METHOD("lay_of_lot", "x", "z", "y", "yaw", "w", "d"), &WorldGen::lay_of_lot);
	ClassDB::bind_method(D_METHOD("on_tarmac", "places", "margin", "own"), &WorldGen::on_tarmac, DEFVAL(Vector3i(0, 0, -1)));
	ClassDB::bind_method(D_METHOD("get_node", "ci", "cj", "k"), &WorldGen::get_node, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("get_cell", "ci", "cj"), &WorldGen::get_cell);
	ClassDB::bind_method(D_METHOD("water_level_at", "x", "z"), &WorldGen::water_level_at);
	ClassDB::bind_method(D_METHOD("river_gap", "x", "z"), &WorldGen::river_gap);
	ClassDB::bind_method(D_METHOD("rivers_near", "min_x", "min_z", "max_x", "max_z"), &WorldGen::rivers_near);
	ClassDB::bind_method(D_METHOD("has_road", "ci", "cj", "dir"), &WorldGen::has_road);
	ClassDB::bind_method(D_METHOD("get_road", "ci", "cj", "dir"), &WorldGen::get_road);
	ClassDB::bind_method(D_METHOD("build_road_section", "ci", "cj", "dir", "i0", "i1", "stride"), &WorldGen::build_road_section);
	ClassDB::bind_method(D_METHOD("get_street_tiles", "ci", "cj"), &WorldGen::get_street_tiles);
	ClassDB::bind_method(D_METHOD("build_street_tile", "ci", "cj", "tx", "tz", "lod", "drive_side"), &WorldGen::build_street_tile);
	ClassDB::bind_method(D_METHOD("build_chunk", "lod", "ix", "iz", "with_collision"), &WorldGen::build_chunk);
	ClassDB::bind_method(D_METHOD("build_water", "ix", "iz", "near"), &WorldGen::build_water);
	ClassDB::bind_method(D_METHOD("build_scatter", "lod", "ix", "iz"), &WorldGen::build_scatter);
	ClassDB::bind_method(D_METHOD("build_plants", "lod", "ix", "iz"), &WorldGen::build_plants);
	ClassDB::bind_method(D_METHOD("wood_at", "x", "z"), &WorldGen::wood_at);
	ClassDB::bind_method(D_METHOD("crop_at", "x", "z"), &WorldGen::crop_at);
	ClassDB::bind_method(D_METHOD("build_grass", "gx", "gz", "cell_size", "spacing"), &WorldGen::build_grass);
	ClassDB::bind_method(D_METHOD("get_site", "ci", "cj", "dir"), &WorldGen::get_site);
	ClassDB::bind_method(D_METHOD("get_spots", "ci", "cj", "dir"), &WorldGen::get_spots);
	ClassDB::bind_static_method("WorldGen", D_METHOD("circuit_line"), &WorldGen::circuit_line);
	ClassDB::bind_method(D_METHOD("find_spawn", "near_x", "near_z", "want_biome"), &WorldGen::find_spawn);
	ClassDB::bind_method(D_METHOD("ensure_region", "min_x", "min_z", "max_x", "max_z"), &WorldGen::ensure_region);
	ClassDB::bind_method(D_METHOD("get_cached_cell_count"), &WorldGen::get_cached_cell_count);
	ClassDB::bind_method(D_METHOD("get_place", "ci", "cj"), &WorldGen::get_place);
	ClassDB::bind_method(D_METHOD("road_line", "ci", "cj", "dir"), &WorldGen::road_line);
	ClassDB::bind_method(D_METHOD("plan_route", "from", "at", "forward", "to", "to_at", "to_side", "to_node", "profile", "turn_cost", "drive_side", "tight"), &WorldGen::plan_route, DEFVAL(Array()));
	ClassDB::bind_method(D_METHOD("plan_turn", "from", "from_forward", "to", "to_forward", "lane_in", "lane_out", "body", "drive_side"), &WorldGen::plan_turn);
	ClassDB::bind_method(D_METHOD("turn_room", "node", "x", "z"), &WorldGen::turn_room);
	ClassDB::bind_method(D_METHOD("plan_shunt", "node", "start", "facing", "gate", "out", "body", "room"), &WorldGen::plan_shunt);
	ClassDB::bind_method(D_METHOD("get_rail", "ti", "tj", "n"), &WorldGen::get_rail);
	ClassDB::bind_method(D_METHOD("make_rail_path", "ti", "tj", "n"), &WorldGen::make_rail_path);
	ClassDB::bind_method(D_METHOD("get_rails_near", "min_x", "min_z", "max_x", "max_z"), &WorldGen::get_rails_near);
	ClassDB::bind_method(D_METHOD("clear_cache"), &WorldGen::clear_cache);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "seed"), "set_seed", "get_seed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "hilliness"), "set_hilliness", "get_hilliness");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "road_twist"), "set_road_twist", "get_road_twist");
}
