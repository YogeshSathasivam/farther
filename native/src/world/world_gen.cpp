#include "world_gen.h"

#include "../util/noise.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>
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

WorldGen::WorldGen() {}
WorldGen::~WorldGen() {}

void WorldGen::set_seed(int64_t p_seed) {
	seed = (uint64_t)p_seed * 0x9e3779b97f4a7c15ULL + 0x1234567ULL;
	clear_cache();
}

void WorldGen::set_hilliness(double v) {
	hilliness = v;
	clear_cache();
}

void WorldGen::set_road_twist(double v) {
	road_twist = v;
	clear_cache();
}

void WorldGen::clear_cache() {
	std::unique_lock<std::shared_mutex> lock(mtx);
	cells.clear();
	buckets.clear();
	node_buckets.clear();
	site_buckets.clear();
	settled.clear();
}

int64_t WorldGen::get_cached_cell_count() const {
	std::shared_lock<std::shared_mutex> lock(mtx);
	return (int64_t)cells.size();
}

// ---------------------------------------------------------------------------
// Terrain
// ---------------------------------------------------------------------------

void WorldGen::fields(double x, double z, Fields &f) const {
	f.cont = fbm(seed + 11, x / 26000.0, z / 26000.0, 4) + 0.12;
	f.coast = smoothstep(-0.20, -0.03, f.cont);
	f.inland = smoothstep(-0.03, 0.30, f.cont);
	double mfield = fbm(seed + 23, x / 15000.0, z / 15000.0, 3);
	f.mount = smoothstep(0.10, 0.46, mfield + 0.3 * f.inland - 0.12) * f.inland;
	f.hfield = clamp01(0.5 + 0.9 * fbm(seed + 37, x / 7000.0, z / 7000.0, 2));
	f.moist = fbm(seed + 43, x / 12000.0, z / 12000.0, 3) + 0.08;
	f.temp = fbm(seed + 47, x / 30000.0, z / 30000.0, 2);
	f.desert = smoothstep(0.16, 0.36, -f.moist) * smoothstep(-0.18, 0.10, f.temp) * (1.0 - f.mount) * f.inland;
}

double WorldGen::height_from_fields(double x, double z, const Fields &f) const {
	double hills = fbm(seed + 41, x / 1500.0, z / 1500.0, 5);
	double amp = lerp(26.0, 165.0, f.hfield * f.hfield) * hilliness * (1.0 - 0.6 * f.desert);
	double h = -80.0 * (1.0 - f.coast) + f.coast * (5.0 + 38.0 * f.inland);
	// Land rises away from the sea, so beaches stay gentle and the interior rolls.
	double rise = 0.2 + 0.8 * smoothstep(0.0, 0.5, f.inland);
	h += hills * amp * (0.25 + 0.75 * f.coast) * rise;
	// Smaller rises and dips between the big hills.
	h += fbm(seed + 44, x / 430.0, z / 430.0, 3) * lerp(5.0, 17.0, f.hfield) * hilliness * f.coast * rise * (1.0 - 0.5 * f.desert);
	if (f.mount > 0.002) {
		double r = ridged(seed + 53, x / 4200.0, z / 4200.0, 6);
		h += f.mount * (60.0 + r * 1450.0) * hilliness;
		// Crags and gullies too small for the ranges themselves.
		h += f.mount * (ridged(seed + 62, x / 210.0, z / 210.0, 4) - 0.35) * 16.0 * hilliness;
	}
	if (f.desert > 0.002) {
		double warp = perlin(seed + 72, x / 900.0, z / 900.0) * 1.6;
		double d = 1.0 - std::fabs(perlin(seed + 71, x / 260.0 + warp, z / 430.0));
		h += f.desert * d * d * 13.0;
	}
	h += fbm(seed + 61, x / 85.0, z / 85.0, 3) * (1.2 + 3.0 * f.mount) * f.coast;
	return h;
}

double WorldGen::base_height(double x, double z) const {
	Fields f;
	fields(x, z, f);
	return height_from_fields(x, z, f);
}

void WorldGen::splat(double x, double z, double h, double ny, const Fields &f, float &rock, float &sand, float &snow, float &dirt) const {
	double steep = 1.0 - ny;
	double n = perlin(seed + 91, x / 37.0, z / 37.0);
	double r = smoothstep(0.16, 0.34, steep + n * 0.04) + f.mount * smoothstep(500.0, 1100.0, h) * 0.5;
	double beach = (1.0 - smoothstep(1.6, 3.4, h + n * 0.8)) * (1.0 - smoothstep(0.05, 0.25, steep));
	double s = std::max(beach, f.desert * (1.0 - r * 0.6));
	double snowline = 900.0 - f.temp * 500.0;
	double sn = smoothstep(snowline - 90.0, snowline + 90.0, h + n * 70.0) * (1.0 - smoothstep(0.30, 0.55, steep));
	double forest_floor = smoothstep(0.05, 0.3, f.moist) * 0.35 * (0.5 + 0.5 * perlin(seed + 92, x / 60.0, z / 60.0));
	double d = clamp01(forest_floor * (1.0 - f.desert));
	rock = (float)clamp01(r);
	sand = (float)clamp01(s * (1.0 - sn));
	snow = (float)clamp01(sn);
	dirt = (float)(d * (1.0 - rock) * (1.0 - sand) * (1.0 - snow));
}

static double tree_density(uint64_t seed, double x, double z, double h, double ny, const WorldGen::Fields &f, double &farm_out, double &hedge_out, double &tint_out) {
	// Farmland: a patchwork of fields with trees only along the hedgerows.
	double farm = (1.0 - smoothstep(0.22, 0.42, f.hfield)) * smoothstep(-0.2, 0.0, f.moist) * (1.0 - f.desert) * (1.0 - f.mount) * smoothstep(0.3, 0.8, f.inland);
	double rx = x * 0.906 - z * 0.423, rz = x * 0.423 + z * 0.906;
	double fx = rx / 230.0, fz = rz / 150.0;
	double cx = std::floor(fx), cz = std::floor(fz);
	double ex = std::min(fx - cx, 1.0 - (fx - cx)) * 230.0;
	double ez = std::min(fz - cz, 1.0 - (fz - cz)) * 150.0;
	double edge = std::min(ex, ez);
	tint_out = hash01(seed, (int64_t)cx, (int64_t)cz, 301);
	hedge_out = farm * (1.0 - smoothstep(2.0, 5.0, edge));
	farm_out = farm;

	double snowline = 900.0 - f.temp * 500.0;
	double base = smoothstep(-0.18, 0.22, f.moist) * (1.0 - f.desert);
	double patch = smoothstep(-0.12, 0.18, fbm(seed + 81, x / 900.0, z / 900.0, 3) + 0.3 * f.moist);
	double d = base * patch;
	d *= smoothstep(2.5, 5.0, h); // no trees on the beach
	d *= smoothstep(0.62, 0.80, ny); // or on cliffs
	d *= 1.0 - smoothstep(snowline - 260.0, snowline - 80.0, h); // tree line
	d = d * (1.0 - farm) + hedge_out * 0.9 + farm * 0.01;
	d += f.desert * 0.015;
	return clamp01(d);
}

// ---------------------------------------------------------------------------
// Road network
// ---------------------------------------------------------------------------

WorldGen::NodeInfo WorldGen::node_at(int64_t ci, int64_t cj) const {
	NodeInfo n;
	for (int k = 0; k < 6; k++) {
		double px = ((double)ci + 0.2 + 0.6 * hash01(seed, ci, cj, 100 + k * 2)) * CELL;
		double pz = ((double)cj + 0.2 + 0.6 * hash01(seed, ci, cj, 101 + k * 2)) * CELL;
		double h = base_height(px, pz);
		if (h < 3.5 || h > 1150.0) {
			continue;
		}
		double hx = base_height(px + 40.0, pz), hz = base_height(px, pz + 40.0);
		double slope = std::max(std::fabs(hx - h), std::fabs(hz - h)) / 40.0;
		if (slope > 0.16 && k < 5) {
			continue;
		}
		// Node height is an average, so the junction sits level in its surroundings.
		double hs = h + hx + hz + base_height(px - 40.0, pz) + base_height(px, pz - 40.0);
		n.exists = true;
		n.x = px;
		n.z = pz;
		n.y = (float)std::max(hs / 5.0, 3.0);
		Fields f;
		fields(px, pz, f);
		double r = hash01(seed, ci, cj, 7);
		bool flat = slope < 0.07 && f.mount < 0.2;
		if (r < 0.07 && flat && f.desert < 0.5) {
			n.type = 3;
		} else if (r < 0.24 && flat) {
			n.type = 2;
		} else if (r < 0.50) {
			n.type = 1;
		} else if (r < 0.64) {
			n.type = 4;
		} else {
			n.type = 0;
		}
		n.radius = n.type == 3 ? 16.0f : (n.type == 2 ? 14.0f : 12.0f);
		return n;
	}
	return n;
}

bool WorldGen::edge_exists(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const {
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
	a = node_at(ci, cj);
	if (!a.exists) {
		return false;
	}
	b = node_at(ci + DI[dir], cj + DJ[dir]);
	if (!b.exists) {
		return false;
	}
	// No road between junctions so far apart in height that it would have to be a ramp.
	double gap = std::sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z));
	return std::fabs((double)b.y - (double)a.y) < gap * 0.085;
}

bool WorldGen::has_road(int64_t ci, int64_t cj, int64_t dir) const {
	NodeInfo a, b;
	return edge_exists(ci, cj, (int)dir, a, b);
}

std::unique_ptr<WorldGen::Road> WorldGen::generate_road(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const {
	auto road = std::make_unique<Road>();
	road->ci = ci;
	road->cj = cj;
	road->dir = dir;
	road->a = a;
	road->b = b;

	double rc = hash01(seed, ci, cj, 220 + dir);
	bool urban = a.type >= 2 || b.type >= 2;
	if (rc < 0.26 || (urban && rc < 0.5)) {
		road->cls = 0;
		road->half_width = 4.2;
		road->speed_limit = 100.0f;
	} else if (rc < 0.80) {
		road->cls = 1;
		road->half_width = 3.3;
		road->speed_limit = 80.0f;
	} else {
		road->cls = 2;
		road->half_width = 2.4;
		road->speed_limit = 50.0f;
	}
	double local_twist = 0.6 + 0.9 * hash01(seed, ci, cj, 230 + dir);
	double k_slope = (road->cls == 0 ? 2.5 : (road->cls == 1 ? 5.0 : 9.0)) * road_twist * local_twist;

	// --- A* over a coarse grid, trading distance against slope and water.
	const double G = 40.0;
	double minx = std::min(a.x, b.x) - ROAD_MARGIN, maxx = std::max(a.x, b.x) + ROAD_MARGIN;
	double minz = std::min(a.z, b.z) - ROAD_MARGIN, maxz = std::max(a.z, b.z) + ROAD_MARGIN;
	int64_t gx0 = ifloor(minx / G), gz0 = ifloor(minz / G);
	int W = (int)(ifloor(maxx / G) - gx0) + 1, H = (int)(ifloor(maxz / G) - gz0) + 1;
	std::vector<float> hcache((size_t)W * H, NAN);
	auto hget = [&](int gx, int gz) -> float {
		float &v = hcache[(size_t)gz * W + gx];
		if (std::isnan(v)) {
			v = (float)base_height((double)(gx0 + gx) * G, (double)(gz0 + gz) * G);
		}
		return v;
	};
	// Each road leaves its junction straight along its own compass direction
	// for a while, and no road may pass close to a junction outside its own
	// sector. That keeps roads to the same junction from sharing a valley and
	// lying on top of each other at different heights.
	// Main and secondary roads may bore through a ridge, well away from settlements.
	static const double TOWN_CLEAR[5] = { 0.0, 200.0, 450.0, 830.0, 0.0 };
	const double clear_a = std::max(330.0, TOWN_CLEAR[a.type]), clear_b = std::max(330.0, TOWN_CLEAR[b.type]);
	const bool may_bore = road->cls != 2 && hash01(seed, ci, cj, 240 + dir) < 0.75;
	static const double EX[4] = { 1.0, 0.0, 0.70710678, 0.70710678 };
	static const double EZ[4] = { 0.0, 1.0, 0.70710678, -0.70710678 };
	const double ux = EX[dir], uz = EZ[dir];
	const double node_gap = std::sqrt((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z));
	const double stub = std::min(220.0, node_gap * 0.3);
	const double keep_out = stub * 1.3;
	const double sax = a.x + ux * stub, saz = a.z + uz * stub;
	const double sbx = b.x - ux * stub, sbz = b.z - uz * stub;
	int sx = (int)(std::llround(sax / G) - gx0), sz = (int)(std::llround(saz / G) - gz0);
	int tx = (int)(std::llround(sbx / G) - gx0), tz = (int)(std::llround(sbz / G) - gz0);
	sx = std::clamp(sx, 0, W - 1);
	sz = std::clamp(sz, 0, H - 1);
	tx = std::clamp(tx, 0, W - 1);
	tz = std::clamp(tz, 0, H - 1);

	std::vector<float> gcost((size_t)W * H, 1e30f);
	std::vector<int32_t> parent((size_t)W * H, -1);
	std::vector<uint8_t> closed((size_t)W * H, 0);
	typedef std::pair<float, int32_t> QE;
	std::priority_queue<QE, std::vector<QE>, std::greater<QE>> open;
	static const int NB[16][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 2, 1 }, { 2, -1 }, { -2, 1 }, { -2, -1 }, { 1, 2 }, { 1, -2 }, { -1, 2 }, { -1, -2 } };
	int start = sz * W + sx, goal = tz * W + tx;
	gcost[start] = 0.0f;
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
		for (int n = 0; may_bore && n < 16; n++) {
			// A tunnel starts where the ground rises steeply ahead, stays under
			// good cover, and comes out at about the same height.
			double unit = G * std::sqrt((double)(NB[n][0] * NB[n][0] + NB[n][1] * NB[n][1]));
			int x1 = cxg + NB[n][0], z1 = czg + NB[n][1];
			if (x1 < 0 || z1 < 0 || x1 >= W || z1 >= H || hc < 8.0f || (hget(x1, z1) - hc) < unit * 0.17) {
				continue;
			}
			for (int k = 2; unit * k <= 560.0; k++) {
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
					covered = hget(cxg + NB[n][0] * m, czg + NB[n][1] * m) - line > need;
				}
				if (!covered) {
					continue;
				}
				int ni = nz * W + nx;
				float ng = gcost[cur] + (float)(dist * 2.0 + 1200.0);
				if (!closed[ni] && ng < gcost[ni]) {
					gcost[ni] = ng;
					parent[ni] = cur;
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
			double dist = G * std::sqrt((double)(NB[n][0] * NB[n][0] + NB[n][1] * NB[n][1]));
			float hn = hget(nx, nz);
			double slope = std::fabs((double)hn - (double)hc) / dist;
			double sr = slope / 0.07;
			double cost = dist * (1.0 + k_slope * sr * sr);
			if (hn < 1.2) {
				cost += dist * 9.0; // water: possible, as a bridge, but expensive
			}
			if (hn > 1250.0) {
				cost += dist * 3.0;
			}
			double wx = (double)(gx0 + nx) * G - a.x, wz = (double)(gz0 + nz) * G - a.z;
			double off = std::fabs(wx * lz - wz * lx);
			if (off > 450.0) {
				cost += dist * (off - 450.0) / 120.0;
			}
			double da = std::sqrt(wx * wx + wz * wz);
			if (da < keep_out && (wx * ux + wz * uz) < da * 0.93) {
				cost += dist * 12.0;
			}
			double bxo = (double)(gx0 + nx) * G - b.x, bzo = (double)(gz0 + nz) * G - b.z;
			double db = std::sqrt(bxo * bxo + bzo * bzo);
			if (db < keep_out && -(bxo * ux + bzo * uz) < db * 0.93) {
				cost += dist * 12.0;
			}
			float ng = gcost[cur] + (float)cost;
			if (ng < gcost[ni]) {
				gcost[ni] = ng;
				parent[ni] = cur;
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
			full.push_back({ b.x - ux * t, b.z - uz * t });
		}
		path.swap(full);
		bored.insert(bored.begin(), (size_t)stub_pts, 0);
		bored.resize(path.size(), 0);
	}

	// --- Smooth the grid path, then resample it evenly.
	auto laplace = [](std::vector<Vec2d> &p, int iterations, int pin) {
		std::vector<Vec2d> q(p.size());
		for (int it = 0; it < iterations; it++) {
			q = p;
			for (size_t i = pin; i + pin < p.size(); i++) {
				q[i].x = p[i].x * 0.5 + (p[i - 1].x + p[i + 1].x) * 0.25;
				q[i].z = p[i].z * 0.5 + (p[i - 1].z + p[i + 1].z) * 0.25;
			}
			p.swap(q);
		}
	};
	if (path.size() > 2) {
		laplace(path, road->cls == 0 ? 10 : 6, 1);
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
	size_t seg = 0;
	for (int i = 0; i < count; i++) {
		double s = total * (double)i / (double)(count - 1);
		while (seg + 2 < path.size() && cum[seg + 1] < s) {
			seg++;
		}
		double span = std::max(cum[seg + 1] - cum[seg], 1e-6);
		under[i] = bored[seg];
		double t = clamp01((s - cum[seg]) / span);
		const Vec2d &p1 = path[seg], &p2 = path[seg + 1];
		const Vec2d &p0 = seg > 0 ? path[seg - 1] : p1;
		const Vec2d &p3 = seg + 2 < path.size() ? path[seg + 2] : p2;
		double t2 = t * t, t3 = t2 * t;
		pts[i].x = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3);
		pts[i].z = 0.5 * ((2.0 * p1.z) + (-p0.z + p2.z) * t + (2.0 * p0.z - 5.0 * p1.z + 4.0 * p2.z - p3.z) * t2 + (-p0.z + 3.0 * p1.z - 3.0 * p2.z + p3.z) * t3);
	}
	laplace(pts, road->cls == 0 ? 60 : (road->cls == 1 ? 36 : 20), 1);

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
	double gmax = road->cls == 0 ? 0.07 : (road->cls == 1 ? 0.10 : 0.14);
	// Where the two ends are further apart in height than that allows, climb
	// evenly along the whole road rather than leaving one sudden ramp.
	double free_len = std::max(road->length - a.radius - b.radius - 16.0, 50.0);
	gmax = std::max(gmax, std::fabs(b.y - a.y) / free_len * 1.08);
	for (int pass = 0; pass < 4; pass++) {
		for (size_t i = 1; i < n; i++) {
			double lim = gmax * (s[i] - s[i - 1]);
			yv[i] = std::clamp(yv[i], yv[i - 1] - lim, yv[i - 1] + lim);
		}
		pin_ends(yv);
		for (size_t i = n - 1; i-- > 0;) {
			double lim = gmax * (s[i + 1] - s[i]);
			yv[i] = std::clamp(yv[i], yv[i + 1] - lim, yv[i + 1] + lim);
		}
		pin_ends(yv);
	}

	// The limits above leave sharp changes of slope where they take hold. Ease
	// them away, then settle gently onto the level of the junction at each end.
	for (int pass = 0; pass < 4; pass++) {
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
	}
	for (size_t i = 0; i < n; i++) {
		yv[i] = lerp((double)a.y, yv[i], smoothstep(a.radius + 3.0, a.radius + 60.0, s[i]));
		yv[i] = lerp((double)b.y, yv[i], smoothstep(b.radius + 3.0, b.radius + 60.0, road->length - s[i]));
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
		road->bridge[i] = (ground[i] < 0.6 && yv[i] - ground[i] > 1.6) ? 1 : 0;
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
		for (int pass = 0; pass < 2; pass++) {
			for (size_t i = 0; i < n; i++) {
				size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : n - 1;
				soft[i] = road->bank[i0] * 0.25f + road->bank[i] * 0.5f + road->bank[i1] * 0.25f;
			}
			road->bank = soft;
		}
	}
	// Built-up stretches: level ground beside the road for buildings, out from
	// each settlement, and here and there a farm in open country.
	static const double TOWN_REACH[5] = { 0.0, 170.0, 420.0, 800.0, 0.0 };
	static const double TOWN_EXTRA[5] = { 0.0, 12.0, 18.0, 24.0, 0.0 };
	road->built.assign(n, 0);
	road->extra.assign(n, 0.0f);
	for (size_t i = 0; i < n; i++) {
		if (road->bridge[i]) {
			continue;
		}
		const NodeInfo *ends[2] = { &a, &b };
		double dist[2] = { s[i], road->length - s[i] };
		for (int e = 0; e < 2; e++) {
			int t = ends[e]->type;
			if (t < 1 || t > 3) {
				continue;
			}
			double f = 1.0 - smoothstep(TOWN_REACH[t] - 60.0, TOWN_REACH[t], dist[e]);
			road->extra[i] = std::max(road->extra[i], (float)(TOWN_EXTRA[t] * f));
			if (dist[e] < TOWN_REACH[t]) {
				road->built[i] = std::max(road->built[i], (uint8_t)t);
			}
		}
	}
	const size_t SLOT = 70;
	for (size_t k = 0; (k + 1) * SLOT < n; k++) {
		uint64_t hsh = hash_combine(seed, (uint64_t)(ci * 4 + dir), (uint64_t)cj, 900 + k);
		if ((double)(hsh & 0xffff) / 65536.0 > 0.3) {
			continue;
		}
		size_t c = k * SLOT + 20 + (size_t)((hsh >> 16) % 30);
		if (c < 8 || c + 8 >= n || s[c] < 300.0 || road->length - s[c] < 300.0 || ground[c] < 3.0) {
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
	place_site(*road);
	return road;
}

// Adds a cell's roads and junction to the spatial index. Caller holds the write lock.
void WorldGen::index_cell(const std::vector<std::unique_ptr<Road>> &made, const NodeInfo &self) {
	for (auto &r : made) {
		const Road *rp = r.get();
		double reach = rp->half_width + 1.5 + 64.0 + 40.0 + 26.0;
		for (size_t i = 0; i + 1 < rp->x.size(); i++) {
			int64_t bx0 = ifloor((std::min(rp->x[i], rp->x[i + 1]) - reach) / BUCKET);
			int64_t bx1 = ifloor((std::max(rp->x[i], rp->x[i + 1]) + reach) / BUCKET);
			int64_t bz0 = ifloor((std::min(rp->z[i], rp->z[i + 1]) - reach) / BUCKET);
			int64_t bz1 = ifloor((std::max(rp->z[i], rp->z[i + 1]) + reach) / BUCKET);
			for (int64_t bz = bz0; bz <= bz1; bz++) {
				for (int64_t bx = bx0; bx <= bx1; bx++) {
					buckets[key(bx, bz)].push_back({ rp, (int)i });
				}
			}
		}
	}
	if (self.exists) {
		double reach = self.radius + 1.0 + 64.0 + 40.0;
		for (int64_t bz = ifloor((self.z - reach) / BUCKET); bz <= ifloor((self.z + reach) / BUCKET); bz++) {
			for (int64_t bx = ifloor((self.x - reach) / BUCKET); bx <= ifloor((self.x + reach) / BUCKET); bx++) {
				node_buckets[key(bx, bz)].push_back(self);
			}
		}
	}
}

// Forgets road cells far from a point, so a very long drive does not keep
// every road it has ever passed in memory.
int64_t WorldGen::evict_far(double x, double z, double radius) {
	std::unique_lock<std::shared_mutex> lock(mtx);
	std::vector<uint64_t> drop;
	for (const auto &kv : cells) {
		int64_t ci = (int32_t)(uint32_t)(kv.first >> 32), cj = (int32_t)(uint32_t)(kv.first & 0xffffffffu);
		double cx = ((double)ci + 0.5) * CELL - x, cz = ((double)cj + 0.5) * CELL - z;
		if (cx * cx + cz * cz > radius * radius) {
			drop.push_back(kv.first);
		}
	}
	if (drop.empty()) {
		return 0;
	}
	for (uint64_t k : drop) {
		cells.erase(k);
		settled.erase(k);
	}
	buckets.clear();
	node_buckets.clear();
	site_buckets.clear();
	for (const auto &kv : cells) {
		int64_t ci = (int32_t)(uint32_t)(kv.first >> 32), cj = (int32_t)(uint32_t)(kv.first & 0xffffffffu);
		index_cell(kv.second, node_at(ci, cj));
		for (const auto &r : kv.second) {
			if (r->site.kind != 0 && settled.count(kv.first) != 0) {
				index_site(r->site);
			}
		}
	}
	return (int64_t)drop.size();
}

void WorldGen::ensure_cell_locked_free(int64_t ci, int64_t cj) {
	uint64_t k = key(ci, cj);
	{
		std::shared_lock<std::shared_mutex> lock(mtx);
		if (cells.find(k) != cells.end()) {
			return;
		}
	}
	std::vector<std::unique_ptr<Road>> made;
	NodeInfo self = node_at(ci, cj);
	for (int dir = 0; dir < 4; dir++) {
		NodeInfo a, b;
		if (edge_exists(ci, cj, dir, a, b)) {
			made.push_back(generate_road(ci, cj, dir, a, b));
		}
	}
	std::unique_lock<std::shared_mutex> lock(mtx);
	if (cells.find(k) != cells.end()) {
		return;
	}
	index_cell(made, self);
	cells[k] = std::move(made);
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

void WorldGen::ensure_region(double minx, double minz, double maxx, double maxz) {
	// An airfield, quarry or circuit lies up to 310 m to the side of its road and shapes the ground 95 m further.
	const double reach = ROAD_MARGIN + 420.0;
	int64_t i0 = ifloor((minx - reach) / CELL) - 1, i1 = ifloor((maxx + reach) / CELL);
	int64_t j0 = ifloor((minz - reach) / CELL) - 1, j1 = ifloor((maxz + reach) / CELL) + 1;
	{
		std::shared_lock<std::shared_mutex> lock(mtx);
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

const WorldGen::Road *WorldGen::find_road(int64_t ci, int64_t cj, int dir) const {
	auto it = cells.find(key(ci, cj));
	if (it == cells.end()) {
		return nullptr;
	}
	for (const auto &r : it->second) {
		if (r->dir == dir) {
			return r.get();
		}
	}
	return nullptr;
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
	int nr = 0;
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
			double ex = lerp((double)r->extra[i], (double)r->extra[i + 1], t);
			double reach = r->half_width + 1.5 + 64.0 + widen * 2.0 + ex;
			if (d > reach) {
				continue;
			}
			double len = std::sqrt(len2) + 1e-9;
			double lat = (dx * (-bz) + dz * bx) / len; // positive on the right
			double yr = lerp(r->y[i], r->y[i + 1], t);
			double bank = lerp(r->bank[i], r->bank[i + 1], t);
			bool bridge = r->bridge[i] || r->bridge[i + 1];
			if (d < hit.dist) {
				hit.dist = d;
				hit.lateral = lat;
				hit.road = r;
				hit.along = (double)i + t;
				hit.on_bridge = bridge;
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
			if (bridge) {
				continue; // bridges leave the ground alone
			}
			if (!bored) {
				hit.verge = std::max(hit.verge, 1.0 - smoothstep(r->half_width + 0.2 + widen * 0.5, r->half_width + 5.0 + widen * 1.5, d));
			}
			double flat0 = r->half_width + 1.6 + widen;
			double flat = flat0 + ex;
			double lat_c = std::clamp(lat, -flat0, flat0);
			double target = yr + bank * lat_c - 0.12 - widen * 0.04;
			double blend = std::clamp(std::fabs(target - base) * 2.2, 6.0, 64.0) + widen;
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
				// Towns and cities stand on bare ground, not meadow.
				hit.verge = std::max(hit.verge, 0.85 * (1.0 - smoothstep(flat - 2.0, flat + 3.0, d)));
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
		if (rcore[q] && (owner < 0 || rd[q] - rds[q]->half_width < rd[owner] - rds[owner]->half_width)) {
			owner = q;
		}
	}
	for (int q = 0; q < nr; q++) {
		wmax = std::max(wmax, rw[q]);
		double w2 = road_share(rq[q]);
		if (owner >= 0) {
			w2 = q == owner ? 1.0 : 0.0;
		}
		wsum += w2;
		tsum += w2 * rt[q];
	}
	auto nit = node_buckets.find(bk);
	if (nit != node_buckets.end()) {
		for (const NodeInfo &nd : nit->second) {
			double dx = x - nd.x, dz = z - nd.z;
			double d = std::sqrt(dx * dx + dz * dz);
			hit.verge = std::max(hit.verge, 1.0 - smoothstep(nd.radius + 0.2 + widen * 0.5, nd.radius + 5.0 + widen * 1.5, d));
			double flat = nd.radius + 1.5 + widen;
			double target = nd.y - 0.12 - widen * 0.04;
			double blend = std::clamp(std::fabs(target - base) * 2.2, 6.0, 64.0) + widen;
			double w = d <= flat ? 1.0 : 1.0 - smoothstep(flat, flat + blend, d);
			if (d <= nd.radius) {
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
				double w2 = road_share(w) * 4.0;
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
	}
	site_query(x, z, base, widen, owner >= 0, hit);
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
	std::shared_lock<std::shared_mutex> lock(mtx);
	RoadHit hit;
	double h = height_nolock(x, z, 0.0, &hit);
	return hit.inside >= 0.0 && hit.dist < hit.road->half_width + TUNNEL_SIDE ? hit.tunnel_y : h;
}

PackedFloat32Array WorldGen::biome_at(double x, double z) const {
	Fields f;
	fields(x, z, f);
	double h = height_from_fields(x, z, f);
	double farm, hedge, tint;
	double trees = tree_density(seed, x, z, h, 1.0, f, farm, hedge, tint);
	PackedFloat32Array out;
	out.resize(10);
	float *w = out.ptrw();
	w[0] = (float)f.coast;
	w[1] = (float)f.inland;
	w[2] = (float)f.mount;
	w[3] = (float)f.hfield;
	w[4] = (float)f.moist;
	w[5] = (float)f.temp;
	w[6] = (float)f.desert;
	w[7] = (float)trees;
	w[8] = (float)farm;
	w[9] = (float)h;
	return out;
}

PackedFloat32Array WorldGen::surface_at(double x, double z) {
	ensure_region(x, z, x, z);
	std::shared_lock<std::shared_mutex> lock(mtx);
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
	} else if (hit.road && hit.dist <= hit.road->half_width) {
		on_road = true;
		surf = (hit.road->cls == 2 && !(hit.built >= 2 && hit.built <= 3)) ? SURF_GRAVEL : SURF_ASPHALT;
	}
	if (hit.road) {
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
			surf = hit.site->kind == 2 ? SURF_GRAVEL : SURF_ASPHALT;
		} else if (h < -0.15) {
			surf = SURF_WATER;
		} else if (snow > 0.5f) {
			surf = SURF_SNOW;
		} else if (rock > 0.55f) {
			surf = SURF_ROCK;
		} else if (sand > 0.5f) {
			surf = SURF_SAND;
		} else if (dirt > 0.45f || (hit.road && hit.dist < hit.road->half_width + 1.4)) {
			surf = hit.road && hit.road->cls != 2 && hit.dist < hit.road->half_width + 1.4 ? SURF_GRAVEL : SURF_DIRT;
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

Dictionary WorldGen::get_node(int64_t ci, int64_t cj) const {
	NodeInfo n = node_at(ci, cj);
	Dictionary d;
	d["exists"] = n.exists;
	if (n.exists) {
		d["x"] = n.x;
		d["z"] = n.z;
		d["y"] = n.y;
		d["type"] = n.type;
		d["radius"] = n.radius;
	}
	return d;
}

Dictionary WorldGen::get_road(int64_t ci, int64_t cj, int64_t dir) {
	Dictionary d;
	NodeInfo a, b;
	if (!edge_exists(ci, cj, (int)dir, a, b)) {
		d["exists"] = false;
		return d;
	}
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<std::shared_mutex> lock(mtx);
	const Road *r = find_road(ci, cj, (int)dir);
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
		br.set((int64_t)i, r->bridge[i]);
		bu.set((int64_t)i, r->built[i]);
		tu.set((int64_t)i, r->tunnel[i]);
	}
	static const int DI[4] = { 1, 0, 1, 1 };
	static const int DJ[4] = { 0, 1, 1, -1 };
	d["exists"] = true;
	d["cls"] = r->cls;
	d["half_width"] = r->half_width;
	d["speed_limit"] = r->speed_limit;
	d["length"] = r->length;
	d["points"] = pts;
	d["y"] = ys;
	d["bank"] = banks;
	d["drop_l"] = dl;
	d["drop_r"] = dr;
	d["bridge"] = br;
	d["built"] = bu;
	d["tunnel"] = tu;
	d["a_radius"] = r->a.radius;
	d["b_radius"] = r->b.radius;
	d["a_type"] = r->a.type;
	d["b_type"] = r->b.type;
	d["to_ci"] = ci + DI[dir];
	d["to_cj"] = cj + DJ[dir];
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
	std::shared_lock<std::shared_mutex> lock(mtx);
	const Road *r = find_road(ci, cj, (int)dir);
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
	// Close by, a row every two metres along a smooth curve, so neither the eye
	// nor a wheel at speed can tell where one piece ends and the next begins.
	const int FINE = 3;
	const bool solid = stride == 1;
	std::vector<double> at;
	if (solid) {
		for (int64_t k = 0; k <= (i1 - i0) * FINE; k++) {
			at.push_back((double)i0 + (double)k / FINE);
		}
	} else {
		for (int64_t i = i0; i < i1; i += stride) {
			at.push_back((double)i);
		}
		at.push_back((double)i1);
	}
	// Distance along the road, for texture mapping and marking fade.
	std::vector<double> s((size_t)n, 0.0);
	for (int64_t i = 1; i < n; i++) {
		double dx = r->x[i] - r->x[i - 1], dz = r->z[i] - r->z[i - 1];
		s[i] = s[i - 1] + std::sqrt(dx * dx + dz * dz);
	}
	double ox = r->x[i0], oz = r->z[i0];
	const double hw = r->half_width;
	const int COLS = 9;
	const double lat[COLS] = { -(hw + 1.6), -(hw + 0.4), -hw, -hw * 0.5, 0.0, hw * 0.5, hw, hw + 0.4, hw + 1.6 };
	const double dy[COLS] = { -0.24, -0.035, 0.0, 0.0, 0.0, 0.0, 0.0, -0.035, -0.24 };
	const double tilt[COLS] = { 0.17, 0.12, 0.0, 0.0, 0.0, 0.0, 0.0, -0.12, -0.17 };
	auto corner = [&](const CurvePoint &c, int col) {
		double l = lat[col];
		return Vector3((float)(c.x - c.tz * l - ox), (float)(c.y + c.bank * l + dy[col]), (float)(c.z + c.tx * l - oz));
	};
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
		double along = lerp(s[i], s[i + 1], f - (double)i);
		int64_t near_i = std::min<int64_t>((int64_t)std::lround(f), n - 1);
		double end_fade = std::min(smoothstep(r->a.radius, r->a.radius + 14.0, along), smoothstep(r->b.radius, r->b.radius + 14.0, r->length - along));
		Vector3 tangent((float)c.tx, (float)c.grade, (float)c.tz);
		// Streets in towns and cities are surfaced even where the road beyond is a track.
		bool street = r->built[near_i] >= 2 && r->built[near_i] <= 3;
		for (int col = 0; col < COLS; col++) {
			int64_t vi = row * COLS + col;
			vw[vi] = corner(c, col);
			Vector3 side((float)-c.tz, (float)(c.bank + tilt[col]), (float)c.tx);
			Vector3 nrm = side.cross(tangent).normalized();
			nw[vi] = nrm.y < 0.0f ? -nrm : nrm;
			uw[vi] = Vector2((float)lat[col], (float)along);
			u2w[vi] = Vector2((float)hw, (r->cls == 2 && street) ? 1.0f : (float)r->cls);
			cw[vi] = Color((float)end_fade, r->bridge[near_i] ? 1.0f : 0.0f, street ? 1.0f : 0.0f, 1.0f - (float)smoothstep(-1.0, 16.0, r->inside[near_i] - (r->tunnel[near_i] ? 0.0f : 1.0f)));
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
		rowsf.front() = std::max(0.0, (double)i0 - 0.06);
		rowsf.back() = std::min((double)(n - 1), (double)i1 + 0.06);
		PackedVector3Array faces;
		faces.resize((rows - 1) * (COLS - 1) * 6);
		Vector3 *fw = faces.ptrw();
		int64_t fi = 0;
		std::vector<Vector3> prev(COLS), here(COLS);
		for (int64_t row = 0; row < rows; row++) {
			CurvePoint c = road_curve(*r, rowsf[(size_t)row]);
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
	return out;
}

Dictionary WorldGen::build_chunk(int64_t lod, int64_t ix, int64_t iz, bool with_collision) {
	const int N = CHUNK_N;
	const int R = N + 3; // one extra ring of samples for normals
	double size = CHUNK_BASE * (double)(1LL << lod);
	double step = size / N;
	double ox = (double)ix * size, oz = (double)iz * size;
	double widen = lod == 0 ? 0.0 : step * 0.75;
	ensure_region(ox - step, oz - step, ox + size + step, oz + size + step);
	std::shared_lock<std::shared_mutex> lock(mtx);

	std::vector<float> hg((size_t)R * R);
	std::vector<float> rw((size_t)R * R);
	std::vector<Fields> fg((size_t)R * R);
	std::vector<uint8_t> portal((size_t)R * R, 0); // see RoadHit
	std::vector<uint8_t> inner((size_t)R * R, 0); // within the opening's width
	std::vector<uint8_t> ground((size_t)R * R, 0); // 1 grass kept short on a site, 2 dug out, 3 trodden beside paving
	for (int j = 0; j < R; j++) {
		for (int i = 0; i < R; i++) {
			double x = ox + (double)(i - 1) * step, z = oz + (double)(j - 1) * step;
			Fields &f = fg[(size_t)j * R + i];
			fields(x, z, f);
			double base = height_from_fields(x, z, f);
			RoadHit hit;
			road_query(x, z, base, widen, hit);
			hg[(size_t)j * R + i] = (float)(hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base);
			rw[(size_t)j * R + i] = (float)hit.verge;
			portal[(size_t)j * R + i] = hit.portal;
			if (hit.site && hit.site_out < (hit.site->kind == 2 ? 45.0 : 3.0)) {
				ground[(size_t)j * R + i] = hit.site->kind == 2 ? (hit.site_out < 0.5 || hit.target < base - 1.0 ? 2 : 0) : (hit.paved_out < 1.0 ? 3 : 1);
			}
			inner[(size_t)j * R + i] = hit.road && hit.dist < hit.road->half_width + TUNNEL_SIDE + 0.4;
		}
	}

	const int V = N + 1;
	int64_t vcount = (int64_t)V * V + (int64_t)V * 4;
	PackedVector3Array verts, norms;
	PackedVector2Array uvs, uv2s;
	PackedColorArray cols;
	PackedInt32Array inds;
	verts.resize(vcount);
	norms.resize(vcount);
	uvs.resize(vcount);
	uv2s.resize(vcount);
	cols.resize(vcount);
	Vector3 *vw = verts.ptrw();
	Vector3 *nw = norms.ptrw();
	Vector2 *uw = uvs.ptrw();
	Vector2 *u2w = uv2s.ptrw();
	Color *cw = cols.ptrw();
	float hmin = 1e30f, hmax = -1e30f;
	for (int j = 0; j < V; j++) {
		for (int i = 0; i < V; i++) {
			size_t g = (size_t)(j + 1) * R + (i + 1);
			float h = hg[g];
			hmin = std::min(hmin, h);
			hmax = std::max(hmax, h);
			Vector3 nrm(hg[g - 1] - hg[g + 1], (float)(2.0 * step), hg[g - R] - hg[g + R]);
			nrm.normalize();
			double x = ox + (double)i * step, z = oz + (double)j * step;
			const Fields &f = fg[g];
			float rock, sand, snow, dirt;
			splat(x, z, h, nrm.y, f, rock, sand, snow, dirt);
			double farm, hedge, tint;
			double trees = tree_density(seed, x, z, h, nrm.y, f, farm, hedge, tint);
			if (ground[g]) {
				farm = 0.0;
				trees = 0.0;
				if (ground[g] >= 2) {
					sand = snow = 0.0f;
					dirt = ground[g] == 2 ? 0.25f : 0.8f;
					rock = ground[g] == 2 ? std::max(rock, 0.72f) : 0.0f;
				}
			}
			int64_t vi = (int64_t)j * V + i;
			vw[vi] = Vector3((float)(i * step), h, (float)(j * step));
			nw[vi] = nrm;
			uw[vi] = Vector2(rw[g], (float)(farm * (0.25 + 0.75 * tint)));
			u2w[vi] = Vector2((float)clamp01(0.5 + f.moist * 1.4), (float)trees);
			cw[vi] = Color(rock, sand, snow, dirt);
		}
	}
	// The ground is left open where a road goes into a tunnel.
	auto open_quad = [&](int i, int j) {
		if (lod > 1) {
			return false;
		}
		size_t g = (size_t)(j + 1) * R + (i + 1);
		int roof = 0, near = 0;
		for (size_t c : { g, g + 1, g + R, g + R + 1 }) {
			roof += portal[c] == 2;
			near += inner[c];
		}
		return roof > 0 && roof < 4 && near > 0;
	};
	inds.resize((int64_t)N * N * 6 + (int64_t)N * 4 * 6);
	int32_t *iw = inds.ptrw();
	int64_t ii = 0;
	for (int j = 0; j < N; j++) {
		for (int i = 0; i < N; i++) {
			int32_t a = j * V + i, b = a + 1, c = a + V, d = c + 1;
			if (open_quad(i, j)) {
				for (int k = 0; k < 6; k++) {
					iw[ii++] = a;
				}
				continue;
			}
			// Alternate the diagonal so the grid has no visible grain.
			if ((i + j) & 1) {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = c;
			} else {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = a;
				iw[ii++] = d;
				iw[ii++] = c;
			}
		}
	}
	// Skirts hide the cracks between chunks of different detail.
	float skirt = (float)(step * 1.5 + 1.0);
	int32_t sbase = V * V;
	auto add_skirt = [&](int side) {
		for (int k = 0; k < V; k++) {
			int i = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int32_t src = j * V + i;
			int32_t dst = sbase + side * V + k;
			vw[dst] = vw[src] - Vector3(0.0f, skirt, 0.0f);
			nw[dst] = nw[src];
			uw[dst] = uw[src];
			u2w[dst] = u2w[src];
			cw[dst] = cw[src];
		}
		for (int k = 0; k < N; k++) {
			int i0 = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j0 = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int i1 = side == 0 ? k + 1 : (side == 1 ? N : (side == 2 ? k + 1 : 0));
			int j1 = side == 0 ? 0 : (side == 1 ? k + 1 : (side == 2 ? N : k + 1));
			int32_t a = j0 * V + i0, b = j1 * V + i1;
			int32_t c = sbase + side * V + k, d = c + 1;
			bool flip = side == 0 || side == 1;
			if (flip) {
				iw[ii++] = a;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = d;
			} else {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = c;
			}
		}
	};
	for (int side = 0; side < 4; side++) {
		add_skirt(side);
	}

	Dictionary out;
	out["size"] = size;
	out["step"] = step;
	out["origin_x"] = ox;
	out["origin_z"] = oz;
	out["min_h"] = hmin;
	out["max_h"] = hmax;
	out["vertices"] = verts;
	out["normals"] = norms;
	out["uvs"] = uvs;
	out["uv2s"] = uv2s;
	out["colors"] = cols;
	out["indices"] = inds;
	if (with_collision) {
		PackedFloat32Array heights;
		heights.resize((int64_t)V * V);
		float *hw = heights.ptrw();
		for (int j = 0; j < V; j++) {
			for (int i = 0; i < V; i++) {
				hw[j * V + i] = hg[(size_t)(j + 1) * R + (i + 1)];
			}
		}
		for (int j = 0; j < N; j++) {
			for (int i = 0; i < N; i++) {
				if (!open_quad(i, j)) {
					continue;
				}
				for (int c = 0; c < 4; c++) {
					int ci = i + (c & 1), cj = j + (c >> 1);
					if (portal[(size_t)(cj + 1) * R + (ci + 1)] == 2) {
						hw[cj * V + ci] = NAN; // the physics engine leaves a hole there
					}
				}
			}
		}
		out["heights"] = heights;
	}
	return out;
}

Dictionary WorldGen::build_scatter(int64_t lod, int64_t ix, int64_t iz) {
	Dictionary out;
	if (lod > 3) {
		return out;
	}
	double size = CHUNK_BASE * (double)(1LL << lod);
	double ox = (double)ix * size, oz = (double)iz * size;
	double spacing = lod <= 1 ? 5.0 : (lod == 2 ? 7.0 : 10.0);
	double thin = (5.0 * 5.0) / (spacing * spacing); // density correction when the grid is coarser
	ensure_region(ox, oz, ox + size, oz + size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	const int TYPES = 6; // 0 conifer, 1 broadleaf, 2 coastal, 3 dry, 4 bush, 5 rock
	std::vector<float> acc[TYPES];
	int64_t gx0 = ifloor(ox / spacing), gz0 = ifloor(oz / spacing);
	int64_t gx1 = ifloor((ox + size) / spacing), gz1 = ifloor((oz + size) / spacing);
	for (int64_t gz = gz0; gz <= gz1; gz++) {
		for (int64_t gx = gx0; gx <= gx1; gx++) {
			uint64_t hsh = hash_combine(seed, gx, gz, 500 + (uint64_t)spacing);
			double r0 = (double)(hsh & 0xffff) / 65536.0;
			double r1 = (double)((hsh >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((hsh >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((hsh >> 48) & 0xffff) / 65536.0;
			double x = ((double)gx + 0.15 + 0.7 * r0) * spacing, z = ((double)gz + 0.15 + 0.7 * r1) * spacing;
			if (x < ox || z < oz || x >= ox + size || z >= oz + size) {
				continue;
			}
			Fields f;
			fields(x, z, f);
			if (f.coast < 0.5) {
				continue;
			}
			double base = height_from_fields(x, z, f);
			if (base < 1.5) {
				continue;
			}
			double hx = base_height(x + 2.0, z), hz = base_height(x, z + 2.0);
			double nx = base - hx, nz = base - hz;
			double ny = 2.0 / std::sqrt(nx * nx + nz * nz + 4.0);
			double farm, hedge, tint;
			double dens = tree_density(seed, x, z, base, ny, f, farm, hedge, tint);
			int type = -1;
			double scale = 1.0;
			if (r2 < dens * 0.42 / thin * (lod >= 2 ? thin : 1.0)) {
				// Trees. Species follows climate and altitude.
				double snowline = 900.0 - f.temp * 500.0;
				double cold = smoothstep(snowline - 700.0, snowline - 300.0, base) + smoothstep(0.05, -0.25, f.temp) * 0.6;
				double pick = hash01(seed, gx, gz, 510);
				if (f.desert > 0.4) {
					type = 3;
				} else if (base < 14.0 && f.temp > 0.02 && f.inland < 0.55 && pick < 0.7) {
					type = 2;
				} else if (pick < clamp01(cold + 0.12)) {
					type = 0;
				} else {
					type = 1;
				}
				scale = 0.75 + 0.6 * r3;
			} else if (lod <= 1) {
				double grass_land = (1.0 - f.desert) * smoothstep(0.6, 0.8, ny);
				if (r3 < 0.035 * grass_land + hedge * 0.5 + f.desert * 0.03) {
					type = 4;
					scale = 0.6 + 0.9 * r0;
				} else if (r3 > 0.985 - 0.05 * f.mount - (1.0 - ny) * 0.25) {
					type = 5;
					scale = 0.5 + 1.8 * r1 * r1;
				}
			}
			if (type < 0) {
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, 0.0, hit);
			if (hit.site && (hit.site_out < (type <= 3 ? 9.0 : 4.0) || (hit.site->kind == 2 && type != 5 && hit.target < base - 1.0))) {
				continue;
			}
			const bool above = hit.inside > 26.0; // high over a tunnel, where the road does not matter
			if (!above && (hit.junction || (hit.weight > 0.55 && !hit.site) || (hit.road && hit.dist < hit.road->half_width + (type <= 3 ? 5.5 : 3.0)))) {
				continue;
			}
			if (hit.road && hit.extra > 0.5 && hit.dist < hit.road->half_width + 1.6 + hit.extra + 9.0) {
				continue; // building ground
			}
			double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
			std::vector<float> &v = acc[type];
			v.push_back((float)(x - ox));
			v.push_back((float)h);
			v.push_back((float)(z - oz));
			v.push_back((float)scale);
			v.push_back((float)(r1 * 6.2831853));
		}
	}
	for (int t = 0; t < TYPES; t++) {
		PackedFloat32Array arr;
		arr.resize((int64_t)acc[t].size());
		if (!acc[t].empty()) {
			memcpy(arr.ptrw(), acc[t].data(), acc[t].size() * sizeof(float));
		}
		out[t] = arr;
	}
	return out;
}

PackedFloat32Array WorldGen::build_grass(int64_t gx, int64_t gz, double cell_size, double spacing) {
	double ox = (double)gx * cell_size, oz = (double)gz * cell_size;
	ensure_region(ox, oz, ox + cell_size, oz + cell_size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	int n = std::max(1, (int)std::round(cell_size / spacing));
	std::vector<float> acc;
	acc.reserve((size_t)n * n * 16);
	for (int j = 0; j < n; j++) {
		for (int i = 0; i < n; i++) {
			int64_t wx = gx * n + i, wz = gz * n + j;
			uint64_t hsh = hash_combine(seed, wx, wz, 600);
			double r0 = (double)(hsh & 0xffff) / 65536.0;
			double r1 = (double)((hsh >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((hsh >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((hsh >> 48) & 0xffff) / 65536.0;
			double x = ox + ((double)i + r0) * spacing, z = oz + ((double)j + r1) * spacing;
			Fields f;
			fields(x, z, f);
			double base = height_from_fields(x, z, f);
			if (base < 1.8) {
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, 0.0, hit);
			if (hit.junction || (hit.road && hit.dist < hit.road->half_width + 0.75 + 0.45 * r3)) {
				continue;
			}
			if (hit.road && hit.extra > 0.5 && hit.built >= 2 && hit.built <= 3 && hit.dist < hit.road->half_width + 1.6 + hit.extra + 1.0) {
				continue; // paved and trodden ground in towns
			}
			const bool on_site = hit.site && hit.site_out < 3.0;
			if (hit.site && (hit.paved_out < 0.35 + 0.4 * r3 || (hit.site->kind == 2 && (hit.site_out < 1.0 || hit.target < base - 1.0)))) {
				continue;
			}
			double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
			double hx = base_height(x + 1.0, z), hz = base_height(x, z + 1.0);
			double nx = base - hx, nz = base - hz;
			double ny = 1.0 / std::sqrt(nx * nx + nz * nz + 1.0);
			float rock, sand, snow, dirt;
			splat(x, z, h, ny, f, rock, sand, snow, dirt);
			// Rock carries no grass once it is mostly rock, rather than a thin scatter of tufts.
			double rock_free = 1.0 - clamp01(((double)rock - 0.22) / 0.33);
			double sand_free = 1.0 - clamp01((double)sand);
			// The ground looks fully white well before the snow share reaches one, so grass stops early.
			double snow_free = 1.0 - clamp01(((double)snow - 0.04) / 0.2);
			double cover = rock_free * (0.08 + 0.92 * sand_free * std::sqrt(sand_free)) * snow_free * (1.0 - dirt * 0.5);
			if (r2 > cover) {
				continue;
			}
			double farm, hedge, tint;
			tree_density(seed, x, z, h, ny, f, farm, hedge, tint);
			bool crop = farm > 0.5 && tint > 0.45 && hedge < 0.05 && !on_site;
			double height = crop ? 0.85 + 0.1 * r3 : (0.35 + 0.5 * r3) * (0.7 + 0.6 * clamp01(0.5 + f.moist));
			if (on_site) {
				height *= 0.45; // mown
			}
			double width = crop ? 0.9 : 0.8 + 0.7 * r2;
			double rot = r1 * 6.2831853;
			double c = std::cos(rot) * width, s = std::sin(rot) * width;
			// MultiMesh layout: a 3x4 transform, then four custom values.
			float t[16] = {
				(float)c, 0.0f, (float)s, (float)(x - ox),
				0.0f, (float)height, 0.0f, (float)h,
				(float)-s, 0.0f, (float)c, (float)(z - oz),
				(float)(clamp01(0.5 + f.moist * 1.4) * (0.12 + 0.88 * sand_free)), crop ? (float)(0.5 + 0.5 * tint) : 0.0f, (float)r3, (float)hit.verge
			};
			acc.insert(acc.end(), t, t + 16);
		}
	}
	PackedFloat32Array arr;
	arr.resize((int64_t)acc.size());
	if (!acc.empty()) {
		memcpy(arr.ptrw(), acc.data(), acc.size() * sizeof(float));
	}
	return arr;
}

Dictionary WorldGen::find_spawn(double near_x, double near_z, int64_t want_biome) {
	// want_biome: -1 any, 0 hills, 1 forest, 2 mountains, 3 desert, 4 coast, 5 farmland, 6 town
	static const int DI[4] = { 1, 0, 1, 1 };
	static const int DJ[4] = { 0, 1, 1, -1 };
	int64_t c0 = ifloor(near_x / CELL), d0 = ifloor(near_z / CELL);
	Dictionary best;
	double best_score = -1e18;
	for (int ring = 0; ring <= 14; ring++) {
		for (int64_t cj = d0 - ring; cj <= d0 + ring; cj++) {
			for (int64_t ci = c0 - ring; ci <= c0 + ring; ci++) {
				if (std::max(std::llabs(ci - c0), std::llabs(cj - d0)) != ring) {
					continue;
				}
				NodeInfo n = node_at(ci, cj);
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
				NodeInfo o = node_at(ci + DI[dir], cj + DJ[dir]);
				double mx = (n.x + o.x) * 0.5, mz = (n.z + o.z) * 0.5;
				Fields f;
				fields(mx, mz, f);
				double h = height_from_fields(mx, mz, f);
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

// The closest point on any road within max_dist, with the road's direction there.
Dictionary WorldGen::nearest_road(double x, double z, double max_dist) {
	Dictionary d;
	d["found"] = false;
	max_dist = std::min(std::max(max_dist, 1.0), 4000.0);
	ensure_region(x - max_dist, z - max_dist, x + max_dist, z + max_dist);
	std::shared_lock<std::shared_mutex> lock(mtx);
	double extra = std::max(0.0, max_dist - 100.0);
	int64_t bx0 = ifloor((x - extra) / BUCKET), bx1 = ifloor((x + extra) / BUCKET);
	int64_t bz0 = ifloor((z - extra) / BUCKET), bz1 = ifloor((z + extra) / BUCKET);
	double best = max_dist * max_dist;
	const Road *br = nullptr;
	int bi = 0;
	double bt = 0.0;
	for (int64_t bz = bz0; bz <= bz1; bz++) {
		for (int64_t bx = bx0; bx <= bx1; bx++) {
			auto it = buckets.find(key(bx, bz));
			if (it == buckets.end()) {
				continue;
			}
			for (const SegRef &sr : it->second) {
				const Road *r = sr.road;
				int i = sr.idx;
				double ax = r->x[i], az = r->z[i];
				double dx = r->x[i + 1] - ax, dz = r->z[i + 1] - az;
				double len2 = dx * dx + dz * dz + 1e-12;
				double t = clamp01(((x - ax) * dx + (z - az) * dz) / len2);
				double px = ax + dx * t - x, pz = az + dz * t - z;
				double d2 = px * px + pz * pz;
				if (d2 < best) {
					best = d2;
					br = r;
					bi = i;
					bt = t;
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
	d["dist"] = std::sqrt(best);
	d["cls"] = br->cls;
	d["half_width"] = br->half_width;
	d["speed_limit"] = br->speed_limit;
	d["count"] = (int64_t)br->x.size();
	return d;
}

// A top-down picture of the land: RGB bytes, row by row, north at the top.
PackedByteArray WorldGen::build_map(double centre_x, double centre_z, double mpp, int64_t size, bool with_roads) {
	PackedByteArray out;
	if (size < 2 || size > 4096) {
		return out;
	}
	double half = mpp * size * 0.5;
	if (with_roads) {
		ensure_region(centre_x - half, centre_z - half, centre_x + half, centre_z + half);
	}
	out.resize(size * size * 3);
	uint8_t *px = out.ptrw();
	std::shared_lock<std::shared_mutex> lock(mtx);
	for (int64_t j = 0; j < size; j++) {
		for (int64_t i = 0; i < size; i++) {
			double x = centre_x - half + (i + 0.5) * mpp;
			double z = centre_z - half + (j + 0.5) * mpp;
			Fields f;
			fields(x, z, f);
			double h = height_from_fields(x, z, f);
			double e = std::max(mpp * 0.5, 4.0);
			double hx = base_height(x + e, z), hz = base_height(x, z + e);
			double nx = (h - hx) / e, nz = (h - hz) / e;
			double ny = 1.0 / std::sqrt(nx * nx + nz * nz + 1.0);
			double shade = std::min(1.25, std::max(0.35, 0.72 + (nx * -0.6 + nz * -0.5) * ny * 1.1));
			double r, g, b;
			if (h < -0.15) {
				double d = clamp01(-h / 60.0);
				r = lerp(0.20, 0.05, d);
				g = lerp(0.42, 0.16, d);
				b = lerp(0.52, 0.30, d);
				shade = 1.0;
			} else {
				float rock, sand, snow, dirt;
				splat(x, z, h, ny, f, rock, sand, snow, dirt);
				double farm, hedge, tint;
				double trees = tree_density(seed, x, z, h, ny, f, farm, hedge, tint);
				double dry = clamp01(-f.moist * 2.0 + 0.3);
				r = lerp(0.30, 0.50, dry);
				g = lerp(0.46, 0.47, dry);
				b = lerp(0.20, 0.26, dry);
				if (farm > 0.0) {
					r = lerp(r, 0.52 + 0.20 * tint, farm);
					g = lerp(g, 0.54 + 0.08 * tint, farm);
					b = lerp(b, 0.24, farm);
				}
				double t = clamp01(trees * 1.2);
				r = lerp(r, 0.13, t);
				g = lerp(g, 0.27, t);
				b = lerp(b, 0.12, t);
				r = lerp(r, 0.78, sand);
				g = lerp(g, 0.70, sand);
				b = lerp(b, 0.50, sand);
				r = lerp(r, 0.47, rock);
				g = lerp(g, 0.45, rock);
				b = lerp(b, 0.43, rock);
				r = lerp(r, 0.95, snow);
				g = lerp(g, 0.96, snow);
				b = lerp(b, 0.98, snow);
			}
			r *= shade;
			g *= shade;
			b *= shade;
			if (with_roads) {
				RoadHit hit;
				road_query(x, z, h, 0.0, hit);
				double reach = std::max(mpp * 0.75, 3.0);
				if (hit.junction) {
					r = 0.98;
					g = 0.95;
					b = 0.85;
				} else if (hit.road && hit.dist < std::max(hit.road->half_width, reach * (hit.road->cls == 0 ? 1.5 : 1.0))) {
					if (hit.road->cls == 0) {
						r = 1.0;
						g = 0.86;
						b = 0.42;
					} else if (hit.road->cls == 1) {
						r = 0.97;
						g = 0.96;
						b = 0.93;
					} else {
						r = 0.72;
						g = 0.62;
						b = 0.48;
					}
				}
			}
			uint8_t *o = px + (j * size + i) * 3;
			o[0] = (uint8_t)(clamp01(r) * 255.0);
			o[1] = (uint8_t)(clamp01(g) * 255.0);
			o[2] = (uint8_t)(clamp01(b) * 255.0);
		}
	}
	return out;
}

void WorldGen::_bind_methods() {
	ClassDB::bind_method(D_METHOD("nearest_road", "x", "z", "max_dist"), &WorldGen::nearest_road);
	ClassDB::bind_method(D_METHOD("evict_far", "x", "z", "radius"), &WorldGen::evict_far);
	ClassDB::bind_method(D_METHOD("build_map", "centre_x", "centre_z", "metres_per_pixel", "size", "with_roads"), &WorldGen::build_map);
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
	ClassDB::bind_method(D_METHOD("get_node", "ci", "cj"), &WorldGen::get_node);
	ClassDB::bind_method(D_METHOD("has_road", "ci", "cj", "dir"), &WorldGen::has_road);
	ClassDB::bind_method(D_METHOD("get_road", "ci", "cj", "dir"), &WorldGen::get_road);
	ClassDB::bind_method(D_METHOD("build_road_section", "ci", "cj", "dir", "i0", "i1", "stride"), &WorldGen::build_road_section);
	ClassDB::bind_method(D_METHOD("build_chunk", "lod", "ix", "iz", "with_collision"), &WorldGen::build_chunk);
	ClassDB::bind_method(D_METHOD("build_scatter", "lod", "ix", "iz"), &WorldGen::build_scatter);
	ClassDB::bind_method(D_METHOD("build_grass", "gx", "gz", "cell_size", "spacing"), &WorldGen::build_grass);
	ClassDB::bind_method(D_METHOD("get_site", "ci", "cj", "dir"), &WorldGen::get_site);
	ClassDB::bind_static_method("WorldGen", D_METHOD("circuit_line"), &WorldGen::circuit_line);
	ClassDB::bind_method(D_METHOD("find_spawn", "near_x", "near_z", "want_biome"), &WorldGen::find_spawn);
	ClassDB::bind_method(D_METHOD("ensure_region", "min_x", "min_z", "max_x", "max_z"), &WorldGen::ensure_region);
	ClassDB::bind_method(D_METHOD("get_cached_cell_count"), &WorldGen::get_cached_cell_count);
	ClassDB::bind_method(D_METHOD("clear_cache"), &WorldGen::clear_cache);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "seed"), "set_seed", "get_seed");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "hilliness"), "set_hilliness", "get_hilliness");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "road_twist"), "set_road_twist", "get_road_twist");
}
