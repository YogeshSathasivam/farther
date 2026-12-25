// Airfields, quarries and race circuits, and the smaller places to find beside a road:
// where they go, and how the land is levelled or dug out for them.

#include "world_gen.h"
#include "world_rivers.h"
#include "world_terrain.h"

#include "../util/noise.h"

#include <algorithm>
#include <cmath>

namespace godot {

using namespace fnoise;

static inline int64_t ifloor(double v) {
	return (int64_t)std::floor(v);
}

// The smaller places. The numbers are those of Places in game/world/places.gd.
enum {
	SPOT_VIEW = 10,
	SPOT_LIGHTHOUSE = 11,
	SPOT_CHAPEL = 12,
	SPOT_CASTLE = 13,
	SPOT_STONES = 14,
	SPOT_CAFE = 15,
	SPOT_WIND = 16,
	SPOT_MAST = 17,
	SPOT_END = 18,
	SPOT_STATION = 20, // beside a level crossing; see lay_station in world_rails.cpp
};

static const double GATE_HALF = 5.0; // half the width of a site's drive

struct SitePoint {
	double x, z;
	double curve = 0.0; // bend, per metre, positive towards +normal (-dz, dx)
};

static const double TRAP_BEND = 1.0 / 58.0; // bends tighter than this have gravel outside them

// The circuit's centre line, in metres from the middle of its site.
static const std::vector<SitePoint> &circuit_shape() {
	static const std::vector<SitePoint> shape = [] {
		static const double P[][2] = { { -150, -84 }, { -50, -84 }, { 60, -84 }, { 160, -84 }, { 214, -66 }, { 226, -20 }, { 194, 18 }, { 134, 20 }, { 88, 42 }, { 78, 88 }, { 40, 114 }, { -18, 110 }, { -48, 74 }, { -42, 28 }, { -74, -4 }, { -118, 8 }, { -134, 58 }, { -166, 98 }, { -210, 84 }, { -226, 20 }, { -214, -54 } };
		const int n = (int)(sizeof(P) / sizeof(P[0]));
		std::vector<SitePoint> pts;
		for (int i = 0; i < n; i++) {
			const double *p0 = P[(i + n - 1) % n], *p1 = P[i], *p2 = P[(i + 1) % n], *p3 = P[(i + 2) % n];
			for (int k = 0; k < 24; k++) {
				double t = k / 24.0, t2 = t * t, t3 = t2 * t;
				double q[2];
				for (int c = 0; c < 2; c++) {
					q[c] = 0.5 * (2.0 * p1[c] + (p2[c] - p0[c]) * t + (2.0 * p0[c] - 5.0 * p1[c] + 4.0 * p2[c] - p3[c]) * t2 + (3.0 * p1[c] - p0[c] - 3.0 * p2[c] + p3[c]) * t3);
				}
				pts.push_back({ q[0], q[1], 0.0 });
			}
		}
		auto even = [](const std::vector<SitePoint> &in, double step) {
			std::vector<SitePoint> out;
			double total = 0.0;
			size_t m = in.size();
			for (size_t i = 0; i < m; i++) {
				total += std::hypot(in[(i + 1) % m].x - in[i].x, in[(i + 1) % m].z - in[i].z);
			}
			int count = (int)std::round(total / step);
			double want = 0.0, gone = 0.0;
			for (size_t i = 0; i < m && (int)out.size() < count; i++) {
				const SitePoint &a = in[i], &b = in[(i + 1) % m];
				double len = std::hypot(b.x - a.x, b.z - a.z);
				while (want <= gone + len && (int)out.size() < count) {
					double t = (want - gone) / std::max(len, 1e-9);
					out.push_back({ a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, 0.0 });
					want = total * (double)out.size() / count;
				}
				gone += len;
			}
			return out;
		};
		pts = even(pts, 3.0);
		for (int pass = 0; pass < 24; pass++) {
			std::vector<SitePoint> q = pts;
			size_t m = pts.size();
			for (size_t i = 0; i < m; i++) {
				const SitePoint &a = q[(i + m - 1) % m], &b = q[(i + 1) % m];
				pts[i] = { q[i].x * 0.5 + (a.x + b.x) * 0.25, q[i].z * 0.5 + (a.z + b.z) * 0.25, 0.0 };
			}
		}
		pts = even(pts, 3.0);
		int m = (int)pts.size();
		std::vector<double> raw(m);
		for (int i = 0; i < m; i++) {
			const SitePoint &a = pts[(i + m - 1) % m], &b = pts[i], &c = pts[(i + 1) % m];
			double ax = b.x - a.x, az = b.z - a.z, bx = c.x - b.x, bz = c.z - b.z;
			raw[i] = (ax * bz - az * bx) / 27.0;
		}
		for (int i = 0; i < m; i++) {
			for (int k = -4; k <= 4; k++) {
				pts[i].curve += raw[(i + k + m) % m] / 9.0;
			}
		}
		return pts;
	}();
	return shape;
}

// x and z of each point, and how sharply the track bends there.
PackedVector3Array WorldGen::circuit_line() {
	PackedVector3Array out;
	for (const SitePoint &p : circuit_shape()) {
		out.push_back(Vector3((float)p.x, (float)p.z, (float)p.curve));
	}
	return out;
}

static double box_out(double u, double v, double u0, double u1, double v0, double v1) {
	double du = std::max(u0 - u, u - u1), dv = std::max(v0 - v, v - v1);
	if (du > 0.0 && dv > 0.0) {
		return std::hypot(du, dv);
	}
	return std::max(du, dv);
}

// Metres from the nearest paving of a site.
static double paving_out(const WorldGen::Site &s, double u, double v) {
	if (s.kind == SPOT_STATION) {
		return box_out(u, v, -s.half_u, s.half_u, -s.half_v, s.half_v);
	}
	double d = box_out(u, v, s.gate_u - GATE_HALF, s.gate_u + GATE_HALF, s.road_v - 1.0, -s.half_v + 4.0);
	if (s.kind == 1) {
		d = std::min(d, box_out(u, v, -385.0, 385.0, 9.0, 39.0)); // runway
		d = std::min(d, box_out(u, v, -8.0, 8.0, -20.0, 12.0)); // taxiway
		d = std::min(d, box_out(u, v, -70.0, 70.0, -58.0, -18.0)); // apron
	} else if (s.kind == 3) {
		d = std::min(d, box_out(u, v, -120.0, 120.0, -138.0, -98.0)); // paddock and pit lane
		d = std::min(d, box_out(u, v, -135.0, 135.0, -99.0, -78.0));
		double mu = s.flip ? -u : u, best = 1e18;
		const std::vector<SitePoint> &line = circuit_shape();
		size_t at = 0;
		for (size_t i = 0; i < line.size(); i++) {
			double du = line[i].x - mu, dv = line[i].z - v;
			double q = du * du + dv * dv;
			if (q < best) {
				best = q;
				at = i;
			}
		}
		best = std::sqrt(best);
		d = std::min(d, best - 6.6);
		if (std::fabs(line[at].curve) > TRAP_BEND) {
			// Gravel lies outside the bend.
			const SitePoint &a = line[at], &b = line[(at + 1) % line.size()];
			double side = (mu - a.x) * -(b.z - a.z) + (v - a.z) * (b.x - a.x);
			if (side * a.curve < 0.0) {
				d = std::min(d, best - 17.2);
			}
		}
	} else if (s.kind == 2) {
		d = std::min(d, box_out(u, v, -s.half_u, s.half_u, -s.half_v, s.half_v));
	} else {
		// Room for a few cars at the front; at a view or a cafe, all the way along.
		const double wide = s.kind == SPOT_VIEW || s.kind == SPOT_CAFE ? s.half_u - 1.0 : std::min(s.half_u - 1.0, 9.0);
		d = std::min(d, box_out(u, v, -wide, wide, -s.half_v, s.kind == SPOT_VIEW ? s.half_v - 3.5 : -s.half_v + 11.0));
	}
	return d;
}

// Tries to find room for one site beside a road: level enough (or, for a
// quarry, with a hillside behind), clear of the road itself, and well away from
// settlements. Whether another road has the same idea is settled later, by
// settle_cell, once all of them are known.
void WorldGen::place_site(Road &road) const {
	size_t n = road.x.size();
	uint64_t salt = hash_combine(seed, (uint64_t)(road.ci * 8 + (road.dir & 7)), (uint64_t)road.cj, 960 + (uint64_t)(road.dir >> 3) * 1000);
	double first = (double)(salt & 0xffff) / 65536.0;
	if (first > 0.36) {
		return;
	}
	int kinds[3] = { 1, 3, 2 };
	int turn = (int)((salt >> 16) % 3);
	for (int k = 0; k < 3; k++) {
		int kind = kinds[(k + turn) % 3];
		if (kind != 2 && road.cls == 2) {
			continue;
		}
		if (kind == 2 && ((salt >> 24) & 0xff) > 215) {
			continue; // quarries fit in many places, so they need some holding back
		}
		Site s;
		s.kind = kind;
		s.salt = salt;
		s.half_u = kind == 1 ? 400.0 : (kind == 2 ? 78.0 : 245.0);
		s.half_v = kind == 1 ? 62.0 : (kind == 2 ? 58.0 : 138.0);
		s.flip = ((salt >> 40) & 1) != 0;
		const double clear = 26.0;
		size_t span = (size_t)(s.half_u / ROAD_STEP) + 6;
		double gone = 0.0;
		std::vector<double> along(n, 0.0);
		for (size_t i = 1; i < n; i++) {
			gone += std::hypot(road.x[i] - road.x[i - 1], road.z[i] - road.z[i - 1]);
			along[i] = gone;
		}
		for (size_t i = span + 4; i + span + 4 < n; i += 7) {
			if (along[i] < 420.0 || gone - along[i] < 420.0) {
				continue;
			}
			bool ok = true;
			for (size_t q = i - span; q <= i + span && ok; q += 2) {
				ok = !road.bridge[q] && !road.built[q] && road.extra[q] <= 0.0f && !road.tunnel[q];
			}
			if (!ok) {
				continue;
			}
			double tx = road.x[i + 2] - road.x[i - 2], tz = road.z[i + 2] - road.z[i - 2];
			double tl = std::hypot(tx, tz);
			tx /= tl;
			tz /= tl;
			for (int side = 0; side < 2 && ok; side++) {
				double sg = side == 0 ? 1.0 : -1.0;
				s.vx = -tz * sg;
				s.vz = tx * sg;
				s.ux = tx;
				s.uz = tz;
				double off = road.half_width + clear + s.half_v;
				s.x = road.x[i] + s.vx * off;
				s.z = road.z[i] + s.vz * off;
				s.road_v = -(clear + s.half_v);
				s.road_y = road.y[i];
				double lo = 1e9, hi = -1e9, sum = 0.0, back = 0.0;
				int cnt = 0;
				bool fits = true;
				for (int a = -4; a <= 4 && fits; a++) {
					for (int b = -2; b <= 2 && fits; b++) {
						double u = s.half_u * a / 4.0, v = s.half_v * b / 2.0;
						double h = base_height(s.x + s.ux * u + s.vx * v, s.z + s.uz * u + s.vz * v);
						lo = std::min(lo, h);
						hi = std::max(hi, h);
						sum += h;
						cnt++;
						if (b == 2) {
							back = std::max(back, h);
						}
						const WetPoint wet = wet_point(*land, s.x + s.ux * u + s.vx * v, s.z + s.uz * u + s.vz * v, h);
						fits = h > 4.0 && wet.gap > 70.0f && !wet.lake && (kind == 2 ? h > s.road_y - 9.0 : hi - lo < 15.0);
					}
				}
				if (!fits || (kind == 2 && (back < s.road_y + 17.0 || hi > s.road_y + 75.0))) {
					continue;
				}
				double mean = sum / cnt;
				if (kind == 2) {
					s.y = s.road_y - 0.8;
				} else {
					if (std::fabs(mean - s.road_y) > 6.0) {
						continue;
					}
					s.y = s.road_y + std::clamp(mean - s.road_y, -1.6, 1.6);
				}
				// The road must keep clear of it all the way.
				for (size_t q = 0; q < n && fits; q++) {
					double dx = road.x[q] - s.x, dz = road.z[q] - s.z;
					double u = dx * s.ux + dz * s.uz, v = dx * s.vx + dz * s.vz;
					fits = box_out(u, v, -s.half_u, s.half_u, -s.half_v, s.half_v) > road.half_width + 9.0;
				}
				if (!fits) {
					continue;
				}
				road.site = s;
				road.planned = s;
				return;
			}
		}
	}
}

// Looks along a road for places where a lighthouse, a ruin, a view and so on would
// stand in the real world, and keeps up to two of them well apart.
void WorldGen::place_spots(Road &road) const {
	const size_t n = road.x.size();
	if (n < 60) {
		return;
	}
	// The later parts of a road are numbered from 8 on: they must not share their luck with the next cell's first ones.
	const uint64_t salt = hash_combine(seed, (uint64_t)(road.ci * 8 + (road.dir & 7)), (uint64_t)road.cj, 961 + (uint64_t)(road.dir >> 3) * 1000);
	const int most = (salt & 3) == 0 ? 0 : ((salt & 3) == 3 ? 2 : 1);
	std::vector<double> along(n, 0.0);
	for (size_t i = 1; i < n; i++) {
		along[i] = along[i - 1] + std::hypot(road.x[i] - road.x[i - 1], road.z[i] - road.z[i - 1]);
	}
	// half length along the road, half depth, gap to the road, how uneven the ground may be
	static const double SIZE[SPOT_END - SPOT_VIEW][4] = { { 24, 8, 2.5, 7 }, { 20, 17, 16, 9 }, { 15, 14, 9, 4.5 }, { 30, 27, 22, 10 }, { 24, 23, 16, 4 }, { 26, 15, 4, 4 }, { 15, 13, 18, 6 }, { 13, 13, 14, 8 } };
	const int turn = (int)((salt >> 8) % (SPOT_END - SPOT_VIEW));
	const size_t from = 20 + (size_t)((salt >> 16) % 40);
	for (int k = 0; k < SPOT_END - SPOT_VIEW && (int)road.spots.size() < most; k++) {
		const int which = (k * 3 + turn) % (SPOT_END - SPOT_VIEW);
		const int kind = SPOT_VIEW + which;
		const uint64_t luck = hash_combine(salt, (uint64_t)kind, 17, 962);
		// Common sights are held back, or nothing else would ever be met.
		static const int CHANCE[SPOT_END - SPOT_VIEW] = { 60, 100, 45, 70, 40, 45, 45, 45 };
		if ((int)(luck % 100) >= CHANCE[which] || (kind == SPOT_CAFE && road.cls == 2)) {
			continue;
		}
		Site s;
		s.kind = kind;
		s.salt = luck;
		s.half_u = SIZE[which][0];
		s.half_v = SIZE[which][1];
		s.flip = ((luck >> 40) & 1) != 0;
		const double clear = SIZE[which][2], uneven = SIZE[which][3];
		const size_t span = (size_t)(s.half_u / ROAD_STEP) + 4;
		bool found = false;
		for (size_t i = from + span; i + span + 20 < n && !found; i += 9) {
			if (along[i] < 300.0 || along[n - 1] - along[i] < 300.0) {
				continue;
			}
			bool ok = true;
			for (size_t q = i - span; q <= i + span && ok; q += 2) {
				// Where the road leans into a bend, paving beside it would meet it at a ledge.
				ok = !road.bridge[q] && !road.built[q] && road.extra[q] <= 0.0f && !road.tunnel[q] && std::fabs(road.bank[q]) < 0.045f;
			}
			if (!ok) {
				continue;
			}
			if ((kind == SPOT_VIEW || kind == SPOT_CAFE) && std::max(std::fabs(road.y[i - span] - road.y[i]), std::fabs(road.y[i + span] - road.y[i])) > 1.3) {
				continue; // open to the road all along, so the road may not climb much there
			}
			double tx = road.x[i + 2] - road.x[i - 2], tz = road.z[i + 2] - road.z[i - 2];
			const double tl = std::hypot(tx, tz);
			tx /= tl;
			tz /= tl;
			for (int side = 0; side < 2 && !found; side++) {
				const double sg = (side == 0) == s.flip ? 1.0 : -1.0;
				s.ux = tx;
				s.uz = tz;
				s.vx = -tz * sg;
				s.vz = tx * sg;
				const double off = road.half_width + clear + s.half_v;
				s.x = road.x[i] + s.vx * off;
				s.z = road.z[i] + s.vz * off;
				s.road_v = -(clear + s.half_v);
				s.road_y = road.y[i];
				auto ground = [&](double u, double v) {
					return base_height(s.x + s.ux * u + s.vx * v, s.z + s.uz * u + s.vz * v);
				};
				const double mid = ground(0.0, 0.0);
				if (mid < 3.0 || std::fabs(mid - s.road_y) > (kind == SPOT_VIEW ? 9.0 : 5.5)) {
					continue;
				}
				// What makes the place worth it, tried first because it rules out most.
				bool fits = true;
				if (kind == SPOT_VIEW) {
					const double a = ground(0.0, 70.0), b = ground(-30.0, 170.0), c = ground(30.0, 330.0);
					fits = a < s.road_y - 9.0 && b < s.road_y - 24.0 && c < s.road_y - 34.0;
				} else if (kind == SPOT_LIGHTHOUSE) {
					fits = false;
					for (double v = 60.0; v <= 300.0 && !fits; v += 40.0) {
						fits = ground(0.0, v) < -1.0 && ground(0.0, v + 260.0) < -1.0;
					}
				} else if (kind == SPOT_CASTLE || kind == SPOT_MAST) {
					double around = 0.0;
					for (int q = 0; q < 8; q++) {
						around += ground(std::cos(q * 0.7854) * 150.0, std::sin(q * 0.7854) * 150.0) / 8.0;
					}
					fits = mid - around > (kind == SPOT_CASTLE ? 7.0 : 10.0);
				} else {
					Fields f;
					fields(s.x, s.z, f);
					double farm, hedge, tint;
					const double trees = tree_density(seed, s.x, s.z, mid, 1.0, f, farm, hedge, tint);
					if (kind == SPOT_STONES) {
						fits = trees < 0.35 && farm < 0.5 && f.desert < 0.3 && f.mount < 0.6;
					} else if (kind == SPOT_WIND) {
						fits = trees < 0.4 && f.mount < 0.45 && mid > 25.0;
						for (int q = 1; q < 4 && fits; q++) {
							fits = ground((q - 2) * 260.0, 170.0) > mid - 22.0;
						}
					} else {
						fits = f.desert < 0.6;
					}
				}
				double lo = 1e9, hi = -1e9;
				for (int a = -2; a <= 2 && fits; a++) {
					for (int b = -2; b <= 2 && fits; b++) {
						const double u = s.half_u * a / 2.0, v = s.half_v * b / 2.0;
						const double x = s.x + s.ux * u + s.vx * v, z = s.z + s.uz * u + s.vz * v;
						const double h = base_height(x, z);
						lo = std::min(lo, h);
						hi = std::max(hi, h);
						const WetPoint wet = wet_point(*land, x, z, h);
						fits = h > 2.5 && wet.gap > 30.0f && !wet.lake && hi - lo < uneven + (kind == SPOT_VIEW ? 7.0 : 0.0);
					}
				}
				if (!fits) {
					continue;
				}
				s.y = kind == SPOT_VIEW ? s.road_y : s.road_y + std::clamp(mid - s.road_y, -4.0, 4.0);
				for (size_t q = 0; q < n && fits; q++) {
					const double dx = road.x[q] - s.x, dz = road.z[q] - s.z;
					fits = box_out(dx * s.ux + dz * s.uz, dx * s.vx + dz * s.vz, -s.half_u, s.half_u, -s.half_v, s.half_v) > road.half_width + 1.5;
				}
				for (const Site &o : road.spots) {
					fits = fits && std::hypot(o.x - s.x, o.z - s.z) > 900.0;
				}
				if (road.planned.kind) {
					fits = fits && std::hypot(road.planned.x - s.x, road.planned.z - s.z) > 700.0;
				}
				if (fits) {
					found = true;
					road.spots.push_back(s);
				}
			}
		}
	}
	road.spots_planned = road.spots;
}

void WorldGen::index_site(const Site &st) {
	each_site_bucket(st, [&](uint64_t k) { site_buckets[k].push_back(&st); });
}

// Whether no other road, settlement or site wants the same ground. Caller holds a
// lock, and every road that could come near has been made.
bool WorldGen::site_is_free(const Road &road, const Site &s) const {
	const double wide = std::hypot(s.half_u, s.half_v);
	for (const auto &kv : cells) {
		for (const auto &rail : kv.second.rails) {
			if (std::fabs(rail->x[0] - s.x) > 5000.0 || std::fabs(rail->z[0] - s.z) > 5000.0) {
				continue;
			}
			for (size_t q = 0; q < rail->x.size(); q++) {
				const double dx = rail->x[q] - s.x, dz = rail->z[q] - s.z;
				if (box_out(dx * s.ux + dz * s.uz, dx * s.vx + dz * s.vz, -s.half_u, s.half_u, s.road_v, s.half_v) < 45.0) {
					return false;
				}
			}
		}
		for (const auto &other : kv.second.roads) {
			const Road &r = *other;
			if (&r == &road) {
				continue;
			}
			if (std::fabs(r.x[0] - s.x) > 9000.0 || std::fabs(r.z[0] - s.z) > 9000.0) {
				continue; // no road reaches that far
			}
			const double room = r.wide() + (s.kind >= SPOT_VIEW ? (r.in_town ? 30.0 : 8.0) : (r.in_town ? 45.0 : 26.0));
			for (size_t q = 0; q < r.x.size(); q++) {
				double dx = r.x[q] - s.x, dz = r.z[q] - s.z;
				if (std::fabs(dx) > wide + room || std::fabs(dz) > wide + room) {
					continue;
				}
				double u = dx * s.ux + dz * s.uz, v = dx * s.vx + dz * s.vz;
				if (box_out(u, v, -s.half_u, s.half_u, -s.half_v, s.half_v) < room || box_out(u, v, -GATE_HALF, GATE_HALF, s.road_v, -s.half_v) < room) {
					return false;
				}
			}
			if (r.station.kind != 0 && std::hypot(r.station.x - s.x, r.station.z - s.z) < wide + 160.0) {
				return false;
			}
			// Two sites too near each other: the one with the smaller number stays. It is
			// compared as first planned, whatever became of it, so the order never matters.
			// The small places give way to the big ones.
			const Site &o = r.planned;
			if (o.kind != 0 && std::hypot(o.x - s.x, o.z - s.z) < wide + std::hypot(o.half_u, o.half_v) + 60.0 && (s.kind >= SPOT_VIEW || o.salt < s.salt)) {
				return false;
			}
			if (s.kind >= SPOT_VIEW) {
				for (const Site &p : r.spots_planned) {
					if (std::hypot(p.x - s.x, p.z - s.z) < 500.0 && p.salt < s.salt) {
						return false;
					}
				}
			}
		}
	}
	return true;
}

// The drive meets the road as it was built in the end, with its banking and its climb.
static void meet_road(const WorldGen::Road &r, WorldGen::Site &s) {
	const double gx = s.x + s.ux * s.gate_u + s.vx * s.road_v, gz = s.z + s.uz * s.gate_u + s.vz * s.road_v;
	const size_t n = r.x.size();
	size_t at = 1;
	double best = 1e18, share = 0.0;
	for (size_t i = 1; i + 2 < n; i++) {
		const double ax = r.x[i + 1] - r.x[i], az = r.z[i + 1] - r.z[i];
		const double t = clamp01(((gx - r.x[i]) * ax + (gz - r.z[i]) * az) / std::max(ax * ax + az * az, 1e-9));
		const double ox = gx - r.x[i] - ax * t, oz = gz - r.z[i] - az * t, q = ox * ox + oz * oz;
		if (q < best) {
			best = q;
			at = i;
			share = t;
		}
	}
	const double dx = r.x[at + 1] - r.x[at], dz = r.z[at + 1] - r.z[at], len = std::hypot(dx, dz) + 1e-9;
	const double lat = std::clamp(((gx - r.x[at]) * -dz + (gz - r.z[at]) * dx) / len, -r.half_width, r.half_width);
	s.road_y = lerp((double)r.y[at], (double)r.y[at + 1], share) + lerp((double)r.bank[at], (double)r.bank[at + 1], share) * lat;
	s.road_slope = (r.y[at + 2] - r.y[at - 1]) / (3.0 * len) * (dx * s.ux + dz * s.uz > 0.0 ? 1.0 : -1.0);
}

void WorldGen::settle_cell(int64_t ci, int64_t cj) {
	const uint64_t k = key(ci, cj);
	while (true) {
		ensure_cell_locked_free(ci, cj);
		std::vector<Site> plans;
		{
			std::shared_lock<QuickLock> lock(mtx);
			if (settled.count(k) != 0) {
				return;
			}
			auto it = cells.find(k);
			if (it == cells.end()) {
				continue; // forgotten in the meantime
			}
			for (const auto &r : it->second.roads) {
				if (r->site.kind != 0) {
					plans.push_back(r->site);
				}
				plans.insert(plans.end(), r->spots.begin(), r->spots.end());
				if (r->station.kind != 0) {
					plans.push_back(r->station);
				}
			}
		}
		// Far enough for the roads of any site that could overlap this one.
		for (const Site &s : plans) {
			ensure_roads(s.x, s.z, s.x, s.z, ROAD_MARGIN + 1300.0);
		}
		std::unique_lock<QuickLock> lock(mtx);
		if (settled.count(k) != 0) {
			return;
		}
		auto it = cells.find(k);
		if (it == cells.end()) {
			continue;
		}
		for (auto &r : it->second.roads) {
			if (r->station.kind != 0) {
				index_site(r->station);
			}
			std::vector<Site> stay;
			for (const Site &p : r->spots) {
				if (site_is_free(*r, p)) {
					stay.push_back(p);
				}
			}
			r->spots.swap(stay);
			for (Site &p : r->spots) {
				meet_road(*r, p);
				index_site(p);
			}
			if (r->site.kind == 0) {
				continue;
			}
			if (site_is_free(*r, r->site)) {
				meet_road(*r, r->site);
				index_site(r->site);
			} else {
				r->site.kind = 0;
			}
		}
		settled.insert(k);
		return;
	}
}

void WorldGen::site_query(double x, double z, double base, double widen, bool road_owns, RoadHit &hit) const {
	auto it = site_buckets.find(key(ifloor(x / BUCKET), ifloor(z / BUCKET)));
	if (it == site_buckets.end()) {
		return;
	}
	for (const Site *sp : it->second) {
		const Site &s = *sp;
		double dx = x - s.x, dz = z - s.z;
		double u = dx * s.ux + dz * s.uz, v = dx * s.vx + dz * s.vz;
		double out = box_out(u, v, -s.half_u, s.half_u, -s.half_v, s.half_v) - widen;
		if (out > 95.0) {
			continue;
		}
		double gate = box_out(u, v, s.gate_u - GATE_HALF - 1.5, s.gate_u + GATE_HALF + 1.5, s.road_v, -s.half_v) - widen;
		hit.site = sp;
		hit.site_out = std::min(out, gate);
		hit.paved_out = out < 30.0 || gate < 10.0 ? paving_out(s, u, v) : 1e9;
		if (road_owns) {
			continue;
		}
		const double before = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
		double cur = before;
		const double plane = s.y - 0.12 - widen * 0.04;
		if (s.kind == 2) {
			// Benches cut into the hill: a steep face, then a ledge, then the next.
			double o = out + (out > 0.0 ? 5.0 * perlin(s.salt, x / 23.0, z / 23.0) * smoothstep(0.0, 6.0, out) : 0.0);
			if (o <= 0.0) {
				cur = plane;
			} else if (cur > plane) {
				double bench = o / 11.0;
				double n = std::floor(bench);
				cur = std::min(cur, plane + 7.0 * (n + smoothstep(0.0, 0.32, bench - n)));
			} else {
				cur = lerp(cur, plane, 1.0 - smoothstep(0.0, std::clamp((plane - cur) * 2.0, 8.0, 50.0), out));
			}
		} else {
			double blend = std::clamp(std::fabs(plane - cur) * 2.6, 8.0, 80.0);
			cur = out <= 0.0 ? plane : lerp(cur, plane, 1.0 - smoothstep(0.0, blend, out));
		}
		// The drive from the road.
		double t = clamp01((v - s.road_v - 1.6) / (-s.half_v - s.road_v - 1.6));
		const double edge_y = s.road_y + s.road_slope * (std::clamp(u, s.gate_u - GATE_HALF - 3.0, s.gate_u + GATE_HALF + 3.0) - s.gate_u);
		double drive = lerp(edge_y - 0.12, s.y - 0.12, t) - widen * 0.04;
		// Beside a road the digging starts gradually, or its edge would be a ledge. The drive
		// itself begins level with the road and needs no such care.
		const double beside = hit.road ? smoothstep(0.0, 10.0, hit.dist - hit.road->firm() - 1.6 - widen) : 1.0;
		cur = lerp(before, cur, beside);
		double blend = std::clamp(std::fabs(drive - cur) * 2.2, 5.0, 30.0);
		hit.weight = 1.0;
		// Only at the gate itself does it touch the road: further along, the road's edge is left alone.
		hit.target = gate <= 0.0 ? drive : lerp(cur, drive, (1.0 - smoothstep(0.0, blend, gate)) * std::max(beside, 1.0 - smoothstep(0.0, 4.0, gate)));
	}
}

static Dictionary tell_site(const WorldGen::Site &s) {
	Dictionary d;
	d["kind"] = s.kind;
	d["x"] = s.x;
	d["z"] = s.z;
	d["y"] = s.y;
	d["ux"] = s.ux;
	d["uz"] = s.uz;
	d["vx"] = s.vx;
	d["vz"] = s.vz;
	d["half_u"] = s.half_u;
	d["half_v"] = s.half_v;
	d["gate_u"] = s.gate_u;
	d["road_v"] = s.road_v;
	d["road_y"] = s.road_y;
	d["road_slope"] = s.road_slope;
	d["flip"] = s.flip;
	d["salt"] = (int64_t)(s.salt >> 1);
	return d;
}

Dictionary WorldGen::get_site(int64_t ci, int64_t cj, int64_t dir) {
	Dictionary d;
	settle_cell(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	const Road *r = find_road(ci, cj, dir);
	if (!r || r->site.kind == 0) {
		return d;
	}
	return tell_site(r->site);
}

// The small places along a road, each as get_site gives the big ones.
Array WorldGen::get_spots(int64_t ci, int64_t cj, int64_t dir) {
	Array out;
	settle_cell(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	const Road *r = find_road(ci, cj, dir);
	if (r) {
		for (const Site &s : r->spots) {
			out.push_back(tell_site(s));
		}
	}
	return out;
}

} // namespace godot
