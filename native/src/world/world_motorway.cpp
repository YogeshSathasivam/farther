// Motorways: a wide net of its own, laid over the net of roads. Its hubs lie in squares of
// four by four cells, clear of settlements; a motorway runs from hub to hub, passes over or
// under nothing at the same level, and is joined to the roads that cross it on bridges, by
// slip roads to a roundabout on each side. Where motorways meet, one runs through and the
// others end on the roundabouts of the same kind of junction.
//
// The steps, each a pure function of the seed and of those before it:
//   hub_at -> laid_motorway (its line and level) -> plain roads -> railways -> motorway (over them) -> raw roads (which bridge it)
//   -> motorway_plan (which crossings are junctions; pieces, slip roads and nodes).

#include "world_gen.h"
#include "world_rivers.h"

#include "../util/noise.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <mutex>
#include <queue>

using namespace fnoise;

namespace godot {

namespace {

const double PI = 3.14159265358979323846;
const int DI[2] = { 1, 0 };
const int DJ[2] = { 0, 1 };
const double SLIP = 420.0; // from a crossing to where its slip roads leave the motorway
const double AWAY = 66.0; // from the middle of the motorway to the roundabouts beside it
const double SLIP_HALF = 2.4;
const double COVER = 16.0; // ground over the road from which it runs in a tunnel
const double HUB_FROM = 0.2; // a hub keeps this share of its wide square clear at each side
const double SERVE = 540.0; // from the middle of services to where their slip roads leave and join
const double SERVE_FLAT = 140.0; // of which they run straight past the pumps and parking
const int64_t NOWHERE = INT32_MIN; // the cell of the place it leads to, where there is none to name
const double JOINT = 1700.0; // a motorway is cut into pieces no longer than about this

inline int64_t ifloor(double v) { return (int64_t)std::floor(v); }
inline int64_t wide_of(int64_t c) { return c >= 0 ? c / WorldGen::WIDE : -((-c + WorldGen::WIDE - 1) / WorldGen::WIDE); }

struct Round {
	double x, z, r, core; // it keeps r away where it can, and core always
};

// A line of straights and wide bends. It is given as corners; the first two and the last two lie on the straights that
// leave the junctions. A corner whose bend has no room between its neighbours is taken out, or a straight at an end made
// longer or shorter, whichever moves the line least and keeps it out of the places. False if there is still no room.
bool wide_bends(std::vector<double> &x, std::vector<double> &z, const std::vector<Round> &keep_off, double radius, double hold) {
	struct P {
		double x, z;
	};
	std::vector<P> p;
	for (size_t i = 0; i < x.size(); i++) {
		p.push_back({ x[i], z[i] });
	}
	auto bend = [](const std::vector<P> &q, size_t i) { // tangent of half the turn at a corner
		if (i == 0 || i + 1 >= q.size()) {
			return 0.0;
		}
		const double ax = q[i].x - q[i - 1].x, az = q[i].z - q[i - 1].z, bx = q[i + 1].x - q[i].x, bz = q[i + 1].z - q[i].z;
		return std::min(std::tan(0.5 * std::fabs(std::atan2(ax * bz - az * bx, ax * bx + az * bz))), 60.0);
	};
	auto room = [&](const std::vector<P> &q, size_t i) { // of the straight from corner i to the next, for bends
		const double l = std::hypot(q[i + 1].x - q[i].x, q[i + 1].z - q[i].z);
		return std::max(l - (i == 0 || i + 2 == q.size() ? hold : 0.0), 1.0);
	};
	auto lacking = [&](const std::vector<P> &q) {
		double sum = 0.0, before = 0.0;
		for (size_t i = 0; i + 1 < q.size(); i++) {
			const double t = bend(q, i + 1);
			sum += std::max(0.0, radius * (before + t) - room(q, i));
			before = t;
		}
		return sum;
	};
	auto aside = [](const P &o, const P &a, const P &b) { // from a point to a straight
		const double dx = b.x - a.x, dz = b.z - a.z, t = clamp01(((o.x - a.x) * dx + (o.z - a.z) * dz) / (dx * dx + dz * dz + 1e-9));
		return std::hypot(a.x + dx * t - o.x, a.z + dz * t - o.z);
	};
	auto deep = [&](const std::vector<P> &q) { // metres that it goes into places
		double sum = 0.0;
		for (const Round &o : keep_off) {
			double least = 1e18;
			for (size_t i = 0; i + 1 < q.size(); i++) {
				least = std::min(least, aside({ o.x, o.z }, q[i], q[i + 1]));
			}
			// To graze a place is better than a sharp bend, to run right through it is not.
			sum += std::max(0.0, o.r - 60.0 - least) + std::max(0.0, o.core - least) * 20.0;
		}
		return sum;
	};
	if (p.size() < 4) {
		return false;
	}
	double now = lacking(p);
	for (int round = 0; round < 200 && now > 0.5; round++) {
		std::vector<P> best;
		double least = 1e18, left = now;
		auto weigh = [&](std::vector<P> &&q, double moved) {
			const double l = lacking(q);
			double cost = l * 3.0 + moved;
			if (cost >= least) {
				return;
			}
			cost += deep(q) * 2.0;
			if (cost < least) {
				least = cost;
				left = l;
				best = std::move(q);
			}
		};
		// Corners that lack room, and their neighbours.
		for (size_t i = 2; i + 2 < p.size(); i++) {
			bool near = false;
			for (size_t k = i - 2; k <= std::min(i + 1, p.size() - 2); k++) {
				near = near || radius * (bend(p, k) + bend(p, k + 1)) > room(p, k);
			}
			if (!near) {
				continue;
			}
			std::vector<P> q = p;
			q.erase(q.begin() + (long)i);
			weigh(std::move(q), aside(p[i], p[i - 1], p[i + 1]));
		}
		for (int e = 0; e < 2; e++) {
			const P &h = e == 0 ? p.front() : p.back(), &on = e == 0 ? p[1] : p[p.size() - 2];
			const double l = std::hypot(on.x - h.x, on.z - h.z);
			for (double to : { 900.0, 1200.0, 1500.0, 1900.0, 2400.0, 3000.0 }) {
				std::vector<P> q = p;
				q[e == 0 ? 1 : q.size() - 2] = { h.x + (on.x - h.x) / l * to, h.z + (on.z - h.z) / l * to };
				if (std::fabs(to - l) > 1.0 && lacking(q) < now - 1.0) {
					weigh(std::move(q), std::fabs(to - l) * 0.3);
				}
			}
		}
		if (best.empty()) {
			break;
		}
		p.swap(best);
		now = left;
	}
	// Each bend as wide as there is room for, without cutting much off its corner.
	x.clear();
	z.clear();
	double at = 1.0;
	for (size_t i = 0; i < p.size(); i++) {
		const double t = bend(p, i);
		if (t < 0.002) {
			x.push_back(p[i].x);
			z.push_back(p[i].z);
			continue;
		}
		const double share = std::min(room(p, i - 1) / (bend(p, i - 1) + t), room(p, i) / (t + bend(p, i + 1)));
		const double r = std::min(share, std::max(radius, 130.0 / (std::sqrt(1.0 + t * t) - 1.0))), cut = r * t;
		at = std::min(at, share / radius);
		double ax = p[i - 1].x - p[i].x, az = p[i - 1].z - p[i].z, bx = p[i + 1].x - p[i].x, bz = p[i + 1].z - p[i].z;
		const double la = std::hypot(ax, az), lb = std::hypot(bx, bz);
		ax /= la, az /= la, bx /= lb, bz /= lb;
		// A circle that touches both straights: its middle lies on the line that halves the corner.
		const double mx = ax + bx, mz = az + bz, ml = std::hypot(mx, mz) + 1e-9, far = r * std::sqrt(1.0 + t * t);
		const double cx = p[i].x + mx / ml * far, cz = p[i].z + mz / ml * far;
		const double sx = p[i].x + ax * cut - cx, sz = p[i].z + az * cut - cz, ex = p[i].x + bx * cut - cx, ez = p[i].z + bz * cut - cz;
		const double turn = std::atan2(sx * ez - sz * ex, sx * ex + sz * ez);
		const int n = std::max(2, (int)std::ceil(std::fabs(turn) * r / 20.0));
		for (int k = 0; k <= n; k++) {
			const double c = std::cos(turn * k / n), s = std::sin(turn * k / n);
			x.push_back(cx + sx * c - sz * s);
			z.push_back(cz + sx * s + sz * c);
		}
	}
	return at > 0.999;
}

// The corners of a line: what lies less than so far beside the straight between two others is left out.
void corners(const std::vector<double> &x, const std::vector<double> &z, size_t i0, size_t i1, double off, std::vector<size_t> &out) {
	double most = 0.0;
	size_t at = i0;
	const double dx = x[i1] - x[i0], dz = z[i1] - z[i0];
	for (size_t i = i0 + 1; i < i1; i++) {
		const double t = clamp01(((x[i] - x[i0]) * dx + (z[i] - z[i0]) * dz) / (dx * dx + dz * dz + 1e-9));
		const double d = std::hypot(x[i0] + dx * t - x[i], z[i0] + dz * t - z[i]);
		if (d > most) {
			most = d;
			at = i;
		}
	}
	if (most > off) {
		corners(x, z, i0, at, off, out);
		out.push_back(at);
		corners(x, z, at, i1, off, out);
	}
}

} // namespace

int WorldGen::motorway_base(int64_t oi, int64_t oj, int64_t si, int64_t sj, int dir) {
	const int64_t di = std::clamp<int64_t>(si - wide_of(oi), -1, 1) + 1, dj = std::clamp<int64_t>(sj - wide_of(oj), -1, 1) + 1;
	return MOTORWAYS + (int)((di * 3 + dj) * 3 + dir) * 512;
}

// ---------------------------------------------------------------------------
// Hubs
// ---------------------------------------------------------------------------

WorldGen::Hub WorldGen::hub_first(int64_t si, int64_t sj) const {
	const uint64_t key_here = key(si, sj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = first_hubs.find(key_here);
		if (it != first_hubs.end()) {
			return it->second;
		}
	}
	Hub h;
	h.si = si;
	h.sj = sj;
	// The most level places are looked at first, and what is near them only until one will do:
	// to know the places round about is the slow part.
	struct Try {
		double x, z, y, rough;
	};
	std::vector<Try> tries;
	for (int k = 0; k < 26; k++) {
		const double px = ((double)si + HUB_FROM + (1.0 - 2.0 * HUB_FROM) * hash01(seed, si, sj, 1300 + k * 2)) * WIDE * CELL;
		const double pz = ((double)sj + HUB_FROM + (1.0 - 2.0 * HUB_FROM) * hash01(seed, si, sj, 1301 + k * 2)) * WIDE * CELL;
		double sum = 0.0, lo = 1e9, hi = -1e9;
		bool dry = true;
		for (int a = 0; a < 9 && dry && hi - lo < 60.0; a++) {
			Fields f;
			double gap, lake;
			const double g = land->survey(px + (a % 3 - 1) * 260.0, pz + (a / 3 - 1) * 260.0, f, gap, lake);
			dry = lake < g && gap > (a == 4 ? 330.0 : 60.0) && g > 5.0 && g < 700.0;
			sum += g;
			lo = std::min(lo, g);
			hi = std::max(hi, g);
		}
		if (dry && hi - lo < 60.0) {
			tries.push_back({ px, pz, std::max(sum / 9.0, 6.0), hi - lo });
		}
	}
	std::sort(tries.begin(), tries.end(), [](const Try &p, const Try &q) { return p.rough < q.rough; });
	for (const Try &t : tries) {
		const int64_t ci = ifloor(t.x / CELL), cj = ifloor(t.z / CELL);
		bool room = true;
		for (int64_t b = cj - 1; b <= cj + 1 && room; b++) {
			for (int64_t a = ci - 1; a <= ci + 1 && room; a++) {
				const NodeInfo n = place_at(a, b);
				if (n.exists) {
					room = std::hypot(n.x - t.x, n.z - t.z) >= 760.0 + (n.type >= 1 && n.type <= 3 ? place_radius(a, b, n) * 1.35 : 0.0);
				}
			}
		}
		if (room) {
			h.exists = true;
			h.x = t.x;
			h.z = t.z;
			h.y = t.y;
			break;
		}
	}
	h.turn = (hash01(seed, si, sj, 1290) - 0.5) * 0.7;
	std::unique_lock<QuickLock> lock(steps_mtx);
	return first_hubs.emplace(key_here, h).first->second;
}

// Whether a motorway leaves a hub to the east (0) or to the south (1).
bool WorldGen::motorway_wanted(int64_t si, int64_t sj, int dir, Hub &a, Hub &b) const {
	if (hash01(seed, si, sj, 1280 + dir) > (dir == 0 ? 0.9 : 0.62)) {
		return false;
	}
	a = hub_first(si, sj);
	b = hub_first(si + DI[dir], sj + DJ[dir]);
	if (!a.exists || !b.exists) {
		return false;
	}
	const double gap_ab = std::hypot(b.x - a.x, b.z - a.z);
	if (std::fabs(b.y - a.y) > gap_ab * 0.022) {
		return false;
	}
	int wet = 0, high = 0;
	double bored = 0.0; // metres that would have to go under a mountain, with no lower way close by
	for (int i = 1; i < 32; i++) {
		const double x = lerp(a.x, b.x, i / 32.0), z = lerp(a.z, b.z, i / 32.0);
		Fields f;
		double gap, lake;
		const double h = land->survey(x, z, f, gap, lake);
		wet += h < 1.5 || lake > h;
		high += h > 850.0;
		const double reach = std::min(a.y + 0.034 * gap_ab * i / 32.0, b.y + 0.034 * gap_ab * (32 - i) / 32.0) + 50.0;
		if (h > reach) {
			bool pass = false;
			for (double side : { -1300.0, 1300.0, -650.0, 650.0 }) {
				pass = pass || land->survey(x - (b.z - a.z) / gap_ab * side, z + (b.x - a.x) / gap_ab * side, f, gap, lake) < reach;
			}
			bored += pass ? 0.0 : gap_ab / 32.0;
		}
	}
	return wet < 6 && high < 6 && bored < 3600.0;
}

WorldGen::Hub WorldGen::hub_at(int64_t si, int64_t sj) const {
	const uint64_t k = key(si, sj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = hub_cache.find(k);
		if (it != hub_cache.end()) {
			return it->second;
		}
	}
	Hub h = hub_first(si, sj);
	Hub a, b;
	const bool there[4] = { h.exists && motorway_wanted(si, sj, 0, a, b), h.exists && motorway_wanted(si, sj, 1, a, b), h.exists && motorway_wanted(si - 1, sj, 0, a, b), h.exists && motorway_wanted(si, sj - 1, 1, a, b) };
	// Turned so that its ways set off towards where they go.
	double dev_x = 0.0, dev_z = 0.0;
	for (int d = 0; d < 4; d++) {
		if (there[d]) {
			const Hub o = hub_first(si + (d == 0) - (d == 2), sj + (d == 1) - (d == 3));
			const double off = std::atan2(o.z - h.z, o.x - h.x) - d * PI * 0.5;
			dev_x += std::cos(off);
			dev_z += std::sin(off);
		}
	}
	if (std::hypot(dev_x, dev_z) > 0.1) {
		h.turn = std::atan2(dev_z, dev_x);
	}
	int count = 0;
	for (int d = 0; d < 4; d++) {
		h.arm[d] = there[d];
		h.angle[d] = h.turn + d * PI * 0.5; // east, south, west, north
		count += there[d];
	}
	h.count = count;
	h.through = (there[0] && there[2]) ? 0 : ((there[1] && there[3]) ? 1 : -1);
	if (count == 2 && h.through < 0) {
		// A bend: both ways bear off so that one runs straight into the other.
		for (int d = 0; d < 4; d++) {
			const int e = (d + 1) % 4;
			if (there[d] && there[e]) {
				h.angle[d] -= PI * 0.25;
				h.angle[e] += PI * 0.25;
				h.through = d + 4;
			}
		}
	}
	h.junction = count >= 3;
	std::unique_lock<QuickLock> lock(steps_mtx);
	return hub_cache.emplace(k, h).first->second;
}

// ---------------------------------------------------------------------------
// The line of a motorway
// ---------------------------------------------------------------------------

WorldGen::CurvePoint WorldGen::Motorway::at(double d) const {
	const size_t n = x.size();
	d = std::clamp(d, 0.0, length);
	size_t i = std::min((size_t)(d / std::max(length / (double)(n - 1), 1e-6)), n - 2);
	while (i > 0 && s[i] > d) {
		i--;
	}
	while (i + 2 < n && s[i + 1] < d) {
		i++;
	}
	const double t = clamp01((d - s[i]) / std::max(s[i + 1] - s[i], 1e-6));
	CurvePoint c;
	c.x = lerp(x[i], x[i + 1], t);
	c.z = lerp(z[i], z[i + 1], t);
	c.y = lerp((double)y[i], (double)y[i + 1], t);
	c.bank = lerp((double)bank[i], (double)bank[i + 1], t);
	const size_t i0 = i > 0 ? i - 1 : 0, i1 = std::min(i + 2, n - 1);
	double dx = lerp(x[i + 1] - x[i0], x[i1] - x[i], t), dz = lerp(z[i + 1] - z[i0], z[i1] - z[i], t);
	const double l = std::hypot(dx, dz) + 1e-9;
	c.tx = dx / l;
	c.tz = dz / l;
	c.grade = (y[i + 1] - y[i]) / std::max(s[i + 1] - s[i], 1e-6);
	return c;
}

// It runs where laid_motorway() has it, and rises over every railway in its way. Railways go to stations beside roads,
// and roads keep clear of motorways, so whatever a railway goes by asks for laid_motorway() alone.
std::shared_ptr<const WorldGen::Motorway> WorldGen::motorway(int64_t si, int64_t sj, int dir) const {
	const uint64_t k = key(si * 2 + dir, sj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = motorway_cache.find(k);
		if (it != motorway_cache.end()) {
			return it->second;
		}
	}
	if (!motorways_made.claim(k)) {
		return motorway(si, sj, dir); // another thread has just made it
	}
	std::shared_ptr<const Motorway> made = laid_motorway(si, sj, dir);
	if (made) {
		std::vector<RailCross> crosses;
		find_crosses(made->x, made->z, made->s, crosses);
		if (!crosses.empty()) {
			auto m = std::make_shared<Motorway>(*made);
			m->crosses = crosses;
			level_motorway(*m);
			made = m;
		}
	}
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		made = motorway_cache.emplace(k, made).first->second;
	}
	motorways_made.done(k);
	return made;
}

std::shared_ptr<const WorldGen::Motorway> WorldGen::laid_motorway(int64_t si, int64_t sj, int dir) const {
	const uint64_t k = key(si * 2 + dir, sj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = laid_cache.find(k);
		if (it != laid_cache.end()) {
			return it->second;
		}
	}
	if (!laid_made.claim(k)) {
		return laid_motorway(si, sj, dir); // another thread has just made it
	}
	auto keep = [&](std::shared_ptr<const Motorway> made) {
		{
			std::unique_lock<QuickLock> lock(steps_mtx);
			made = laid_cache.emplace(k, made).first->second;
		}
		laid_made.done(k);
		return made;
	};
	Hub a, b;
	if (!motorway_wanted(si, sj, dir, a, b)) {
		return keep(nullptr);
	}
	a = hub_at(si, sj);
	b = hub_at(si + DI[dir], sj + DJ[dir]);
	auto m = std::make_shared<Motorway>();
	m->si = si;
	m->sj = sj;
	m->dir = dir;
	m->number = dir == 0 ? (int)(((sj % 40) + 40) % 40) * 2 + 2 : (int)(((si % 40) + 40) % 40) * 2 + 1;
	m->lanes = hash01(seed, si, sj, 1270 + dir) < 0.4 ? 3 : 2;
	const double aa = a.angle[dir], ab = b.angle[dir + 2];
	const double ux = std::cos(aa), uz = std::sin(aa), vx = std::cos(ab), vz = std::sin(ab); // both away from their hubs

	// What it keeps clear of.
	std::vector<Round> keep_off;
	const double G = 100.0, WANDER = 2600.0;
	const double minx = std::min(a.x, b.x) - WANDER, maxx = std::max(a.x, b.x) + WANDER, minz = std::min(a.z, b.z) - WANDER, maxz = std::max(a.z, b.z) + WANDER;
	for (int64_t cj = ifloor(minz / CELL) - 1; cj <= ifloor(maxz / CELL) + 1; cj++) {
		for (int64_t ci = ifloor(minx / CELL) - 1; ci <= ifloor(maxx / CELL) + 1; ci++) {
			const NodeInfo n = place_at(ci, cj);
			if (n.exists) {
				keep_off.push_back({ n.x, n.z, n.type >= 1 && n.type <= 3 ? place_radius(ci, cj, n) * 1.35 + 360.0 : 430.0, n.type >= 1 && n.type <= 3 ? place_radius(ci, cj, n) * 1.1 + 100.0 : 170.0 });
			}
		}
	}
	const int64_t gx0 = ifloor(minx / G), gz0 = ifloor(minz / G);
	const int W = (int)(ifloor(maxx / G) - gx0) + 1, H = (int)(ifloor(maxz / G) - gz0) + 1;
	std::vector<float> hc((size_t)W * H, NAN), g((size_t)W * H, 1e30f);
	std::vector<uint8_t> shut((size_t)W * H, 0), closed((size_t)W * H, 0);
	std::vector<int32_t> from((size_t)W * H, -1);
	for (const Round &o : keep_off) {
		for (int64_t j = ifloor((o.z - o.r) / G); j <= ifloor((o.z + o.r) / G) + 1; j++) {
			for (int64_t i = ifloor((o.x - o.r) / G); i <= ifloor((o.x + o.r) / G) + 1; i++) {
				if (i >= gx0 && j >= gz0 && i < gx0 + W && j < gz0 + H && std::hypot(i * G - o.x, j * G - o.z) < o.r) {
					shut[(size_t)((j - gz0) * W + (i - gx0))] = 1;
				}
			}
		}
	}
	std::vector<uint8_t> wet((size_t)W * H, 0); // 1 by a river, 2 in a lake
	auto high = [&](int i) {
		float &v = hc[(size_t)i];
		if (std::isnan(v)) {
			Fields f;
			double gap, lake;
			v = (float)land->survey((double)(gx0 + i % W) * G, (double)(gz0 + i / W) * G, f, gap, lake);
			wet[(size_t)i] = lake > v ? 2 : (gap < 60.0 ? 1 : 0);
		}
		return v;
	};
	std::vector<double> px, pz;
	// Evenly spaced, then drawn taut in long bends that still keep clear of places.
	auto even = [](std::vector<double> &x, std::vector<double> &z, double step) {
		std::vector<double> s(x.size(), 0.0);
		for (size_t i = 1; i < x.size(); i++) {
			s[i] = s[i - 1] + std::hypot(x[i] - x[i - 1], z[i] - z[i - 1]);
		}
		const size_t n = (size_t)std::max(8.0, std::ceil(s.back() / step)) + 1;
		std::vector<double> qx(n), qz(n);
		size_t k = 0;
		for (size_t i = 0; i < n; i++) {
			const double d = s.back() * (double)i / (double)(n - 1);
			while (k + 2 < s.size() && s[k + 1] < d) {
				k++;
			}
			const double t = clamp01((d - s[k]) / std::max(s[k + 1] - s[k], 1e-6));
			qx[i] = lerp(x[k], x[k + 1], t);
			qz[i] = lerp(z[k], z[k + 1], t);
		}
		x.swap(qx);
		z.swap(qz);
	};
	auto relax = [&](std::vector<double> &x, std::vector<double> &z, int passes, size_t pin, size_t soft) {
		std::vector<double> qx, qz;
		for (int p = 0; p < passes; p++) {
			qx = x;
			qz = z;
			for (size_t i = pin; i + pin < x.size(); i++) {
				// Less and less towards the straights that are held at the ends, or there would be a corner.
				const double w = 0.3 * std::min(1.0, (double)(std::min(i, x.size() - 1 - i) - pin) / (double)soft);
				x[i] = qx[i] * (1.0 - 2.0 * w) + (qx[i - 1] + qx[i + 1]) * w;
				z[i] = qz[i] * (1.0 - 2.0 * w) + (qz[i - 1] + qz[i + 1]) * w;
			}
		}
	};
	// It leaves each junction straight on. If no gentle line comes of that, it is looked for once more with longer straights.
	double most_worth = -1e18;
	std::vector<double> best_x, best_z;
	const std::vector<uint8_t> places = shut;
	for (double STUB : { 1000.0, 1700.0, 2400.0 }) {
		if (std::hypot(b.x - a.x, b.z - a.z) < STUB * 2.6 && !best_x.empty()) {
			break;
		}
		const double around = STUB + 300.0;
		shut = places;
		std::fill(g.begin(), g.end(), 1e30f);
		std::fill(closed.begin(), closed.end(), (uint8_t)0);
		std::fill(from.begin(), from.end(), -1);
		// Off the straight at each end it goes on outwards: beside it and behind it there is no way.
		for (const Hub *h : { &a, &b }) {
			const double wx = h == &a ? ux : vx, wz = h == &a ? uz : vz;
			for (int64_t j = ifloor((h->z - around) / G); j <= ifloor((h->z + around) / G); j++) {
				for (int64_t i = ifloor((h->x - around) / G); i <= ifloor((h->x + around) / G); i++) {
					const double dx = i * G - h->x, dz = j * G - h->z, on = dx * wx + dz * wz, off = std::fabs(dx * wz - dz * wx);
					if (i >= gx0 && j >= gz0 && i < gx0 + W && j < gz0 + H && on < STUB - 110.0 + off * 0.25 && std::hypot(dx, dz) < around) {
						shut[(size_t)((j - gz0) * W + (i - gx0))] = 2;
					}
				}
			}
		}
		auto spot = [&](double x, double z) {
			return (int)(std::clamp<int64_t>(std::llround(z / G) - gz0, 0, H - 1) * W + std::clamp<int64_t>(std::llround(x / G) - gx0, 0, W - 1));
		};
		const int start = spot(a.x + ux * STUB, a.z + uz * STUB), goal = spot(b.x + vx * STUB, b.z + vz * STUB);
		static const int NB[16][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 2, 1 }, { 2, -1 }, { -2, 1 }, { -2, -1 }, { 1, 2 }, { 1, -2 }, { -1, 2 }, { -1, -2 } };
		typedef std::pair<float, int32_t> QE;
		std::priority_queue<QE, std::vector<QE>, std::greater<QE>> open;
		g[(size_t)start] = 0.0f;
		open.push({ 0.0f, start });
		while (!open.empty()) {
			const int cur = open.top().second;
			open.pop();
			if (closed[(size_t)cur]) {
				continue;
			}
			closed[(size_t)cur] = 1;
			if (cur == goal) {
				break;
			}
			const int cx = cur % W, cz = cur / W;
			for (const auto &nb : NB) {
				const int nx = cx + nb[0], nz = cz + nb[1];
				if (nx < 0 || nz < 0 || nx >= W || nz >= H) {
					continue;
				}
				const int ni = nz * W + nx;
				if (closed[(size_t)ni]) {
					continue;
				}
				const double dist = G * std::hypot((double)nb[0], (double)nb[1]);
				const double sr = std::fabs((double)high(ni) - (double)high(cur)) / dist / 0.035;
				double cost = dist * (1.0 + 0.8 * sr * sr);
				if (high(ni) < 1.5f) {
					cost += dist * 6.0;
				}
				cost += dist * (wet[(size_t)ni] == 2 ? 9.0 : (wet[(size_t)ni] ? 1.6 : 0.0));
				if (shut[(size_t)ni]) {
					cost += dist * (shut[(size_t)ni] == 2 ? 150.0 : 25.0);
				}
				const float ng = g[(size_t)cur] + (float)cost;
				if (ng < g[(size_t)ni]) {
					g[(size_t)ni] = ng;
					from[(size_t)ni] = cur;
					open.push({ ng + (float)(G * std::hypot((double)(goal % W - nx), (double)(goal / W - nz))), ni });
				}
			}
		}
		std::vector<double> wx, wz;
		for (int cur = goal; cur >= 0; cur = from[(size_t)cur]) {
			wx.push_back((double)(gx0 + cur % W) * G);
			wz.push_back((double)(gz0 + cur / W) * G);
		}
		std::reverse(wx.begin(), wx.end());
		std::reverse(wz.begin(), wz.end());
		std::vector<size_t> turns;
		corners(wx, wz, 0, wx.size() - 1, 90.0, turns);
		px = { a.x, a.x + ux * STUB };
		pz = { a.z, a.z + uz * STUB };
		for (size_t i : turns) {
			px.push_back(wx[i]);
			pz.push_back(wz[i]);
		}
		px.insert(px.end(), { b.x + vx * STUB, b.x });
		pz.insert(pz.end(), { b.z + vz * STUB, b.z });
		const bool wide = wide_bends(px, pz, keep_off, 700.0, 560.0);
		// Into and out of each bend little by little.
		even(px, pz, 20.0);
		relax(px, pz, 120, 25, 20);
		even(px, pz, ROAD_STEP);
		relax(px, pz, 60, (size_t)std::lround(420.0 / ROAD_STEP), 10);
		double least = 1e9;
		for (size_t i = 6; i + 6 < px.size(); i++) {
			const double ax = px[i] - px[i - 5], az = pz[i] - pz[i - 5], bx = px[i + 5] - px[i], bz = pz[i + 5] - pz[i];
			least = std::min(least, 0.5 * (std::hypot(ax, az) + std::hypot(bx, bz)) / std::max(std::fabs(std::atan2(ax * bz - az * bx, ax * bx + az * bz)), 1e-9));
		}
		double into = 0.0;
		for (const Round &o : keep_off) {
			double beside = 1e18;
			for (size_t i = 0; i < px.size(); i += 6) {
				beside = std::min(beside, std::hypot(px[i] - o.x, pz[i] - o.z));
			}
			into += std::max(0.0, o.core - beside);
		}
		const bool clear = into < 1.0;
		const double worth = std::min(least, 1000.0) * 0.1 + (least > 400.0 ? 5000.0 : 0.0) - into * 10.0;
		if (worth > most_worth) {
			most_worth = worth;
			best_x = px;
			best_z = pz;
		}
		if (clear && (wide || least > 440.0)) {
			break;
		}
	}
	px = best_x;
	pz = best_z;

	const size_t n = px.size();
	m->x = px;
	m->z = pz;
	m->s.assign(n, 0.0);
	for (size_t i = 1; i < n; i++) {
		m->s[i] = m->s[i - 1] + std::hypot(px[i] - px[i - 1], pz[i] - pz[i - 1]);
	}
	m->length = m->s.back();
	level_motorway(*m);
	return keep(m);
}

void WorldGen::level_motorway(Motorway &way) const {
	Motorway *m = &way;
	const int dir = m->dir;
	const Hub a = hub_at(m->si, m->sj), b = hub_at(m->si + DI[dir], m->sj + DJ[dir]);
	const std::vector<double> &px = m->x, &pz = m->z;
	const size_t n = px.size();

	// --- Level: the lie of the land, evened out over some hundred metres, never steeper than 1 in 25.
	std::vector<double> ground(n), y(n), t(n);
	std::vector<uint8_t> near_wet(n, 0);
	for (size_t i = 0; i < n; i++) {
		Fields f;
		double gap, lake;
		ground[i] = land->survey(px[i], pz[i], f, gap, lake);
		near_wet[i] = gap < 110.0 || lake > ground[i] - 8.0 || ground[i] < 6.0;
	}
	// The true ground and the exact water only where there is some: all else is known well enough.
	std::vector<std::pair<size_t, size_t>> runs;
	const size_t reach = (size_t)(140.0 / ROAD_STEP);
	for (size_t i = 0; i < n; i++) {
		if (near_wet[i]) {
			const size_t lo = i > reach ? i - reach : 0, hi = std::min(n, i + reach);
			if (!runs.empty() && lo <= runs.back().second) {
				runs.back().second = hi;
			} else {
				runs.push_back({ lo, hi });
			}
		}
	}
	for (const auto &q : runs) {
		for (size_t i = q.first; i < q.second; i++) {
			ground[i] = base_height(px[i], pz[i]);
		}
	}
	std::vector<uint8_t> over_water(n, 0), over_sea(n, 0);
	for (const auto &q : runs) {
		for (size_t i = q.first; i < q.second; i++) {
			if (ground[i] < 6.0) {
				const size_t i0 = i > 0 ? i - 1 : 0, i1 = std::min(i + 1, n - 1);
				const double dx = px[i1] - px[i0], dz = pz[i1] - pz[i0], dl = std::hypot(dx, dz) + 1e-9, o = m->edge() + 4.0;
				over_sea[i] = std::min({ ground[i], base_height(px[i] - dz / dl * o, pz[i] + dx / dl * o), base_height(px[i] + dz / dl * o, pz[i] - dx / dl * o) }) < 0.3;
			}
		}
	}
	auto over = [&](std::vector<double> &level) {
		for (const auto &q : runs) {
			const auto part = [&](const std::vector<double> &v) { return std::vector<double>(v.begin() + (long)q.first, v.begin() + (long)q.second); };
			std::vector<double> l = part(level);
			std::vector<uint8_t> o, beside;
			if (l.size() > 2) {
				cross_water(*land, part(px), part(pz), part(m->s), part(ground), m->edge() + 2.0, l, o, beside);
				std::copy(l.begin(), l.end(), level.begin() + (long)q.first);
				std::copy(o.begin(), o.end(), over_water.begin() + (long)q.first);
			}
		}
	};
	y = ground;
	over(y);
	for (double &v : y) {
		v = std::max(v, 6.0);
	}
	// One that ends at a junction of others comes in at the height of their bridge.
	const double ya = a.y + (a.junction && a.through != dir ? CLEAR : 0.0), yb = b.y + (b.junction && b.through != dir ? CLEAR : 0.0);
	const double most = 0.038;
	auto pin = [&](double most) { // level at the ends, and from there on no higher or lower than can be reached
		for (size_t i = 0; i < n; i++) {
			const double da = most * std::max(m->s[i] - 480.0, 0.0), db = most * std::max(m->length - m->s[i] - 480.0, 0.0);
			y[i] = std::clamp(y[i], std::min(std::max(ya - da, yb - db), std::min(ya + da, yb + db)), std::max(std::max(ya - da, yb - db), std::min(ya + da, yb + db)));
		}
	};
	auto box = [&](int half) {
		double sum = 0.0;
		std::vector<double> run(n + 1, 0.0);
		for (size_t i = 0; i < n; i++) {
			sum += y[i];
			run[i + 1] = sum;
		}
		for (size_t i = 0; i < n; i++) {
			const size_t lo = i > (size_t)half ? i - (size_t)half : 0, hi = std::min(n, i + (size_t)half + 1);
			t[i] = (run[hi] - run[lo]) / (double)(hi - lo);
		}
		y.swap(t);
	};
	pin(most);
	for (int p = 0; p < 3; p++) {
		box(28);
	}
	pin(most);
	for (int p = 0; p < 3; p++) {
		for (size_t i = 1; i < n; i++) {
			const double lim = most * (m->s[i] - m->s[i - 1]);
			y[i] = std::clamp(y[i], y[i - 1] - lim, y[i - 1] + lim);
		}
		for (size_t i = n - 1; i-- > 0;) {
			const double lim = most * (m->s[i + 1] - m->s[i]);
			y[i] = std::clamp(y[i], y[i + 1] - lim, y[i + 1] + lim);
		}
		pin(most);
	}
	for (int p = 0; p < 3; p++) {
		box(18);
	}
	pin(most); // what the last easing moved near the ends
	box(6);
	box(6);
	for (size_t i = 0; i < n; i++) {
		if (m->s[i] < 400.0 || m->length - m->s[i] < 400.0) {
			y[i] = m->s[i] < 400.0 ? ya : yb;
		}
	}
	// Where there was no way but close past a place, it goes by in a cutting: the roads from there have no length to
	// climb onto their bridges over it.
	std::vector<std::array<double, 2>> middles; // of the places beside it, and their levels
	std::vector<double> levels;
	const auto [west, east] = std::minmax_element(px.begin(), px.end());
	const auto [north, south] = std::minmax_element(pz.begin(), pz.end());
	for (int64_t cj = ifloor(*north / CELL) - 1; cj <= ifloor(*south / CELL) + 1; cj++) {
		for (int64_t ci = ifloor(*west / CELL) - 1; ci <= ifloor(*east / CELL) + 1; ci++) {
			const NodeInfo place = place_at(ci, cj);
			if (place.exists) {
				middles.push_back({ place.x, place.z });
				levels.push_back(place.y);
			}
		}
	}
	bool lower = false;
	t = y;
	for (size_t i = 0; i < n; i++) {
		for (size_t q = 0; q < middles.size(); q++) {
			const double d = std::hypot(px[i] - middles[q][0], pz[i] - middles[q][1]);
			if (d < 170.0) {
				t[i] = std::min(t[i], std::max(levels[q] - CLEAR - 0.3 + 0.06 * std::max(0.0, d - 60.0), 6.0));
				lower = lower || t[i] < y[i];
			}
		}
	}
	if (lower) {
		for (size_t i = 1; i < n; i++) {
			t[i] = std::min(t[i], t[i - 1] + most * (m->s[i] - m->s[i - 1]));
		}
		for (size_t i = n - 1; i-- > 0;) {
			t[i] = std::min(t[i], t[i + 1] + most * (m->s[i + 1] - m->s[i]));
		}
		y = t;
		pin(0.044);
		box(6);
		box(6);
		for (size_t i = 0; i < n; i++) {
			if (m->s[i] < 400.0 || m->length - m->s[i] < 400.0) {
				y[i] = m->s[i] < 400.0 ? ya : yb;
			}
		}
	}
	// What is still missing over the water: it climbs in good time, never more steeply than anywhere else. Water high
	// above it, over a tunnel, does not matter.
	t = y;
	over(t);
	bool higher = false;
	for (size_t i = 0; i < n; i++) {
		const bool under = ground[i] - y[i] > COVER;
		over_water[i] = over_water[i] && !under;
		t[i] = over_water[i] && t[i] > y[i] + 0.01 ? t[i] + 0.8 : y[i];
		higher = higher || t[i] > y[i];
	}
	std::vector<uint8_t> over_rail(n, 0);
	over_rails(m->crosses, px, pz, m->s, m->edge() + m->shoulder, ground, y, t, over_rail);
	for (size_t i = 0; i < n; i++) {
		higher = higher || t[i] > y[i];
	}
	const double OVER = 0.044; // where it climbs all the way there is no height left for a bridge at the usual slope
	if (higher) {
		for (size_t i = 1; i < n; i++) {
			t[i] = std::max(t[i], t[i - 1] - OVER * (m->s[i] - m->s[i - 1]));
		}
		for (size_t i = n - 1; i-- > 0;) {
			t[i] = std::max(t[i], t[i + 1] - OVER * (m->s[i + 1] - m->s[i]));
		}
		y = t;
		pin(OVER);
		box(6);
		box(6);
		for (size_t i = 0; i < n; i++) {
			if (m->s[i] < 400.0 || m->length - m->s[i] < 400.0) {
				y[i] = m->s[i] < 400.0 ? ya : yb;
			}
		}
	}
	m->y.resize(n);
	m->bank.assign(n, 0.0f);
	m->bridge.assign(n, 0);
	for (size_t i = 0; i < n; i++) {
		m->y[i] = (float)y[i];
		const size_t i0 = i > 5 ? i - 6 : 0, i1 = std::min(i + 6, n - 1);
		const double ax = px[i] - px[i0], az = pz[i] - pz[i0], bx = px[i1] - px[i], bz = pz[i1] - pz[i];
		const double la = std::hypot(ax, az), lb = std::hypot(bx, bz);
		if (la > 1.0 && lb > 1.0) {
			const double c = (ax * bz - az * bx) / (la * lb) / (0.5 * (la + lb));
			m->bank[i] = (float)(-std::clamp(c * 33.0 * 33.0 / 9.81 * 0.35, -0.045, 0.045) * std::min(smoothstep(460.0, 620.0, m->s[i]), smoothstep(460.0, 620.0, m->length - m->s[i])));
		}
		m->bridge[i] = over_water[i] || over_sea[i] || over_rail[i] || y[i] - ground[i] > 13.0;
	}
	// Bridges reach a little on to the land, and short gaps between two are bridged as well.
	std::vector<uint8_t> br = m->bridge;
	for (size_t i = 0; i < n; i++) {
		for (size_t q = i > 3 ? i - 3 : 0; q <= std::min(i + 3, n - 1); q++) {
			br[i] = br[i] || m->bridge[q];
		}
	}
	size_t last = n;
	for (size_t i = 0; i < n; i++) {
		if (br[i]) {
			if (last < n && i - last < 12) {
				std::fill(br.begin() + (long)last, br.begin() + (long)i, (uint8_t)1);
			}
			last = i;
		}
		if (m->s[i] < 460.0 || m->length - m->s[i] < 460.0) {
			br[i] = 0;
		}
	}
	for (size_t i = 0; i < n; i++) {
		br[i] = over_rail[i] ? 2 : br[i]; // 2: the cutting under it stays open
	}
	m->bridge = br;
	// Tunnels: where there is a hill over it, from where that is thick enough all across for a roof.
	m->tunnel.assign(n, 0);
	m->inside.assign(n, 0.0f);
	auto roofed = [&](size_t i) {
		if (ground[i] - y[i] < TUNNEL_ROOF || br[i] || m->s[i] < 700.0 || m->length - m->s[i] < 700.0) {
			return false;
		}
		const size_t i0 = i > 0 ? i - 1 : 0, i1 = std::min(i + 1, n - 1);
		const double dx = px[i1] - px[i0], dz = pz[i1] - pz[i0], dl = std::hypot(dx, dz) + 1e-9;
		for (double off : { -1.0, 0.0, 1.0 }) {
			const double o = off * (m->edge() + 6.0);
			if (base_height(px[i] - dz / dl * o, pz[i] + dx / dl * o) - y[i] < TUNNEL_ROOF + 0.6) {
				return false;
			}
		}
		return true;
	};
	for (size_t i = 0; i < n; i++) {
		if (!roofed(i)) {
			continue;
		}
		size_t j = i;
		double deepest = 0.0;
		while (j + 1 < n && roofed(j + 1)) {
			j++;
			deepest = std::max(deepest, ground[j] - y[j]);
		}
		if (j - i >= 20 && deepest > COVER) {
			for (size_t k = i; k <= j; k++) {
				m->tunnel[k] = 1;
				m->inside[k] = (float)std::min(m->s[k] - m->s[i], m->s[j] - m->s[k]);
			}
		}
		i = j;
	}
}

// Every motorway whose line may come into a box.
std::vector<std::shared_ptr<const WorldGen::Motorway>> WorldGen::motorways_in(double minx, double minz, double maxx, double maxz, bool laid) const {
	std::vector<std::shared_ptr<const Motorway>> out;
	std::vector<std::array<int64_t, 3>> near;
	const double S = WIDE * CELL, SPREAD = 2700.0;
	for (int64_t sj = ifloor((minz - SPREAD) / S) - 1; sj <= ifloor((maxz + SPREAD) / S); sj++) {
		for (int64_t si = ifloor((minx - SPREAD) / S) - 1; si <= ifloor((maxx + SPREAD) / S); si++) {
			for (int dir = 0; dir < 2; dir++) {
				// First by where its ends can be at all, then by where they are: the line itself takes longest.
				const double x0 = ((double)si + HUB_FROM) * S - SPREAD, x1 = ((double)(si + DI[dir]) + 1.0 - HUB_FROM) * S + SPREAD;
				const double z0 = ((double)sj + HUB_FROM) * S - SPREAD, z1 = ((double)(sj + DJ[dir]) + 1.0 - HUB_FROM) * S + SPREAD;
				if (x1 < minx || x0 > maxx || z1 < minz || z0 > maxz) {
					continue;
				}
				Hub a, b;
				if (!motorway_wanted(si, sj, dir, a, b) || std::max(a.x, b.x) + SPREAD < minx || std::min(a.x, b.x) - SPREAD > maxx || std::max(a.z, b.z) + SPREAD < minz || std::min(a.z, b.z) - SPREAD > maxz) {
					continue;
				}
				near.push_back({ si, sj, dir });
			}
		}
	}
	std::vector<std::array<int64_t, 3>> fresh;
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		const auto &known = laid ? laid_cache : motorway_cache;
		for (const auto &q : near) {
			if (known.find(key(q[0] * 2 + q[2], q[1])) == known.end()) {
				fresh.push_back(q);
			}
		}
	}
	together(fresh.size(), [&](size_t i) { laid ? laid_motorway(fresh[i][0], fresh[i][1], (int)fresh[i][2]) : motorway(fresh[i][0], fresh[i][1], (int)fresh[i][2]); });
	for (const auto &q : near) {
		const std::shared_ptr<const Motorway> m = laid ? laid_motorway(q[0], q[1], (int)q[2]) : motorway(q[0], q[1], (int)q[2]);
		if (!m) {
			continue;
		}
		for (size_t i = 0; i < m->x.size(); i += 8) {
			if (m->x[i] > minx - 50.0 && m->x[i] < maxx + 50.0 && m->z[i] > minz - 50.0 && m->z[i] < maxz + 50.0) {
				out.push_back(m);
				break;
			}
		}
	}
	return out;
}

// ---------------------------------------------------------------------------
// Junctions, pieces and slip roads
// ---------------------------------------------------------------------------

// Lays out the motorways round a place before any cell there asks for them. Nothing changes but who waits for it.
void WorldGen::motorways_ahead(double x, double z, double reach) const {
	const std::vector<std::shared_ptr<const Motorway>> ways = motorways_in(x - reach, z - reach, x + reach, z + reach);
	together(ways.size(), [&](size_t i) { motorway_plan(ways[i]->si, ways[i]->sj, ways[i]->dir); });
}

std::shared_ptr<const WorldGen::MotorwayPlan> WorldGen::motorway_plan(int64_t si, int64_t sj, int dir) const {
	const uint64_t k = key(si * 3 + dir, sj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = motorway_plans.find(k);
		if (it != motorway_plans.end()) {
			return it->second;
		}
	}
	Land::Once &once = dir < 2 ? motorway_plans_made : hub_plans_made;
	if (!once.claim(k)) {
		return motorway_plan(si, sj, dir);
	}
	std::shared_ptr<const MotorwayPlan> kept;
	auto made = std::make_shared<MotorwayPlan>();
	if (dir < 2) {
		plan_motorway(si, sj, dir, *made);
	} else {
		plan_hub(si, sj, *made);
	}
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		kept = motorway_plans.emplace(k, made).first->second;
	}
	once.done(k);
	return kept;
}

// A node of the motorway net at a place, numbered within its cell.
WorldGen::NodeInfo WorldGen::motorway_node(const Motorway &m, int number, double x, double z, double y) {
	NodeInfo n;
	n.exists = true;
	n.ci = ifloor(x / CELL);
	n.cj = ifloor(z / CELL);
	n.k = motorway_base(n.ci, n.cj, m.si, m.sj, m.dir) + number;
	n.x = x;
	n.z = z;
	n.y = (float)y;
	n.outside = true;
	n.radius = 0.0f;
	n.core = 0.0;
	n.control = town::MERGE;
	return n;
}

// The slip roads of a junction at d along a motorway. left and right are its roundabouts.
void WorldGen::plan_slips(const Motorway &m, double d, const NodeInfo ends[2], const NodeInfo &left, const NodeInfo &right, int number, MotorwayPlan &out) const {
	const CurvePoint mid = m.at(d);
	const double edge = m.edge(), lane = edge - 0.35 - LANE_WIDE * 0.5, beside = edge + SLIP_HALF;
	for (int q = 0; q < 4; q++) {
		// 0: off on the right, 1: on at the right, 2: off on the left, 3: on at the left; as run by those who keep right.
		const bool on = q & 1, far_side = q & 2;
		const double way = far_side ? -1.0 : 1.0; // the way it runs along the motorway
		const NodeInfo &ring = far_side ? left : right;
		const bool before = on == far_side; // whether it meets the motorway before the crossing
		const NodeInfo &end = ends[before ? 0 : 1];
		const double sm = before ? d - SLIP : d + SLIP;
		const double rx = ring.x - mid.x, rz = ring.z - mid.z;
		const double sr = d + rx * mid.tx + rz * mid.tz;
		const CurvePoint foot = m.at(sr);
		const double off = std::fabs((ring.x - foot.x) * -foot.tz + (ring.z - foot.z) * foot.tx);
		const double run = std::fabs(sr - sm);
		const int n = std::max(24, (int)std::ceil(run / ROAD_STEP)) + 1;
		auto r = std::make_unique<Road>();
		r->kind = 3;
		r->cls = 0;
		r->lanes = 1;
		r->one_way = true;
		r->lane_width = LANE_WIDE;
		r->half_width = SLIP_HALF;
		r->speed_limit = 80.0f;
		// It keeps to the level of the motorway while it runs beside it. Then it goes up or down to the
		// roundabout as it moves away, a little later than that, so that the two never stand apart like steps.
		for (int i = 0; i < n; i++) {
			const double u = run * i / (n - 1); // metres from the motorway's end
			const CurvePoint c = m.at(sm < sr ? sm + u : sm - u);
			double o = lerp(lane, beside, smoothstep(0.0, 75.0, u));
			o = lerp(o, off, smoothstep(110.0, run - 40.0, u));
			const double side = far_side ? -o : o;
			r->x.push_back(c.x - c.tz * side);
			r->z.push_back(c.z + c.tx * side);
			const double k = smoothstep(110.0, run - 40.0, u);
			const double by = std::min(o, beside);
			r->y.push_back((float)lerp(c.y + c.bank * (far_side ? -by : by), (double)ring.y, smoothstep(120.0, run - 40.0, u)));
			r->bank.push_back((float)(c.bank * way * (1.0 - k)));
			const double inner = o - edge; // how far it is paved on the side of the motorway
			r->left.push_back((float)std::min(inner, SLIP_HALF + 0.6));
			r->verge_l.push_back((float)std::clamp(inner - SLIP_HALF - 0.6, 0.0, 1.6)); // nothing of it may stand up in a lane of the motorway
			r->right.push_back((float)std::max(SLIP_HALF + 0.9, edge + m.shoulder - o));
			r->beside.push_back(inner < SLIP_HALF + 0.05 ? 1 : 0);
		}
		if (on) {
			for (auto *v : { &r->x, &r->z }) {
				std::reverse(v->begin(), v->end());
			}
			for (auto *v : { &r->y, &r->bank, &r->left, &r->right, &r->verge_l }) {
				std::reverse(v->begin(), v->end());
			}
			std::reverse(r->beside.begin(), r->beside.end());
		}
		r->a = on ? ring : end;
		r->b = on ? end : ring;
		finish_road(*r, m, number + q, out);
	}
}

// Services on both sides of a motorway: a slip road that leaves it, runs past parking, a
// building and pumps, and joins it again.
void WorldGen::plan_services(const Motorway &m, double d, const NodeInfo &before, const NodeInfo &after, int number, MotorwayPlan &out) const {
	const CurvePoint mid = m.at(d);
	const double edge = m.edge(), lane = edge - 0.35 - LANE_WIDE * 0.5, beside = edge + SLIP_HALF;
	for (int q = 0; q < 2; q++) {
		const double hand = q == 0 ? 1.0 : -1.0; // the side of the motorway it is on, and the way it runs
		const int n = (int)std::ceil(SERVE * 2.0 / ROAD_STEP) + 1;
		Road r;
		r.kind = 3;
		r.cls = 0;
		r.lanes = 1;
		r.one_way = true;
		r.lane_width = LANE_WIDE;
		r.half_width = SLIP_HALF;
		r.speed_limit = 50.0f;
		for (int i = 0; i < n; i++) {
			const double at = hand * (-SERVE + SERVE * 2.0 * i / (n - 1)); // along the motorway from the middle
			const CurvePoint c = m.at(d + at);
			const double u = SERVE - std::fabs(at);
			double o = lerp(lane, beside, smoothstep(0.0, 75.0, u));
			o = lerp(o, AWAY, smoothstep(110.0, SERVE - SERVE_FLAT, u));
			const double side = hand * o, level = smoothstep(110.0, SERVE - SERVE_FLAT, u);
			r.x.push_back(c.x - c.tz * side);
			r.z.push_back(c.z + c.tx * side);
			r.y.push_back((float)(c.y + c.bank * side * (1.0 - level)));
			r.bank.push_back((float)(c.bank * hand * (1.0 - level)));
			const double inner = o - edge;
			r.left.push_back((float)std::min(inner, SLIP_HALF + 0.6));
			r.verge_l.push_back((float)std::clamp(inner - SLIP_HALF - 0.6, 0.0, 1.6)); // nothing of it may stand up in a lane of the motorway
			r.right.push_back((float)std::max(SLIP_HALF + 0.9, edge + m.shoulder - o));
			r.beside.push_back(inner < SLIP_HALF + 0.05 ? 1 : 0);
		}
		r.a = q == 0 ? before : after;
		r.b = q == 0 ? after : before;
		finish_road(r, m, number + q, out);
		const Road &slip = *out.roads.back();

		auto s = std::make_shared<Settlement>();
		s->slot = 5;
		s->first_street = slip.dir;
		s->first_node = motorway_base(slip.ci, slip.cj, m.si, m.sj, m.dir) + 400 + q * 8; // numbers of the facilities
		s->middle.exists = true;
		s->middle.ci = slip.ci;
		s->middle.cj = slip.cj;
		s->middle.x = mid.x - mid.tz * hand * (AWAY + 50.0);
		s->middle.z = mid.z + mid.tx * hand * (AWAY + 50.0);
		s->middle.y = (float)mid.y;
		// In the order a driver comes to them. at is the middle of each, along the slip road.
		const struct { int use; double at, w, d; } parts[3] = { { town::CAR_PARK, -92.0, 58.0, 72.0 }, { town::SERVICES, -8.0, 96.0, 84.0 }, { town::FUEL, 82.0, 58.0, 44.0 } };
		for (const auto &p : parts) {
			const CurvePoint c = m.at(d + p.at * hand);
			const double o = hand * (AWAY + SLIP_HALF + 3.0 + p.d * 0.5);
			town::Lot l;
			l.x = c.x - c.tz * o;
			l.z = c.z + c.tx * o;
			l.y = c.y;
			// It faces the slip road: towards the motorway.
			l.yaw = std::atan2(c.tz * hand, -c.tx * hand);
			l.w = p.w;
			l.d = p.d;
			l.use = p.use;
			l.kind = p.use;
			l.seed = (uint32_t)(hash01(seed, m.si * 7 + q, m.sj * 5 + m.dir, 1290 + p.use) * 4294967295.0);
			if (p.use == town::CAR_PARK) {
				l.seed &= ~3u; // the board says "Car Park" and no street's name, see kit_places.cpp
			}
			l.street = 0;
			l.district = town::OPEN;
			l.side = 1;
			double least = 1e18, gone = 0.0;
			for (size_t i = 0; i < slip.x.size(); i++) {
				gone += i > 0 ? std::hypot(slip.x[i] - slip.x[i - 1], slip.z[i] - slip.z[i - 1]) : 0.0;
				const double far = std::hypot(slip.x[i] - l.x, slip.z[i] - l.z);
				if (far < least) {
					least = far;
					l.along = gone;
				}
			}
			s->plan.facilities.push_back(l);
		}
		// The ground: as high as the motorway beside it, easing into the country round about.
		const double half_u = SERVE_FLAT + 10.0, v0 = AWAY - 6.0, v1 = AWAY + 96.0, EASE = 50.0;
		town::Ground &g = s->plan.ground;
		const double reach = std::hypot(half_u + EASE, (v1 - v0) * 0.5 + EASE) + 12.0;
		g.x0 = std::floor((s->middle.x - reach) / g.step) * g.step;
		g.z0 = std::floor((s->middle.z - reach) / g.step) * g.step;
		g.w = g.h = (int)std::ceil(reach * 2.0 / g.step) + 2;
		for (int j = 0; j < g.h; j++) {
			for (int i = 0; i < g.w; i++) {
				const double dx = g.x0 + i * g.step - mid.x, dz = g.z0 + j * g.step - mid.z;
				const double u = dx * mid.tx + dz * mid.tz, v = (dx * -mid.tz + dz * mid.tx) * hand;
				const double past = std::max(std::fabs(u) - half_u, std::max(v0 - v, v - v1));
				g.y.push_back((float)(m.at(d + std::clamp(u, -half_u, half_u)).y - 0.06));
				g.share.push_back((float)(1.0 - smoothstep(0.0, EASE, past)));
			}
		}
		s->radius = s->plan.extent = reach;
		out.services.push_back(s);
	}
}

// Numbers a road of the motorway net, measures it and puts it on the plan.
void WorldGen::finish_road(Road &made, const Motorway &m, int number, MotorwayPlan &out) const {
	auto r = std::make_unique<Road>(std::move(made));
	const size_t n = r->x.size(), mid = n / 2;
	r->ci = ifloor(r->x[mid] / CELL);
	r->cj = ifloor(r->z[mid] / CELL);
	r->dir = motorway_base(r->ci, r->cj, m.si, m.sj, m.dir) + number;
	r->length = 0.0;
	for (size_t i = 1; i < n; i++) {
		r->length += std::hypot(r->x[i] - r->x[i - 1], r->z[i] - r->z[i - 1]);
	}
	r->drop_l.assign(n, 0.0f);
	r->drop_r.assign(n, 0.0f);
	for (size_t i = 0; i < n; i++) {
		const size_t i0 = i > 0 ? i - 1 : 0, i1 = std::min(i + 1, n - 1);
		const double dx = r->x[i1] - r->x[i0], dz = r->z[i1] - r->z[i0], l = std::hypot(dx, dz) + 1e-9;
		const double off = r->half_width + r->shoulder + 8.0;
		r->drop_r[i] = (float)(base_height(r->x[i] - dz / l * off, r->z[i] + dx / l * off) - r->y[i]);
		r->drop_l[i] = (float)(base_height(r->x[i] + dz / l * off, r->z[i] - dx / l * off) - r->y[i]);
	}
	if (r->bridge.size() != n) {
		r->bridge.assign(n, 0);
	}
	r->built.assign(n, 0);
	r->extra.assign(n, 0.0f);
	clear_rings(*r, r->a.control == town::ROUNDABOUT, r->b.control == town::ROUNDABOUT);
	if (r->tunnel.size() != n) {
		r->tunnel.assign(n, 0);
		r->inside.assign(n, 0.0f);
	}
	for (size_t i = 0; i < n; i++) {
		if (r->tunnel[i]) {
			r->drop_l[i] = r->drop_r[i] = 0.0f;
		}
	}
	out.roads.push_back(std::move(r));
}

// Where a slip road and the motorway part, one is soon higher than the other: the verge of the slip road and
// some grass for the slope come between it and the hard shoulder.
void WorldGen::part_shoulders(MotorwayPlan &out) const {
	for (const auto &m : out.roads) {
		if (m->kind != 2) {
			continue;
		}
		const size_t last = m->x.size() - 1;
		for (const auto &r : out.roads) {
			if (r->kind != 3) {
				continue;
			}
			for (size_t i = 0; i < r->x.size(); i++) {
				if (r->verge_l[i] <= 0.0f) {
					continue; // paved together
				}
				// The points of both are evenly spaced, so the nearest is soon found.
				size_t at = 0;
				double least = 1e18;
				for (size_t j = 0; j <= last;) {
					const double far = std::hypot(m->x[j] - r->x[i], m->z[j] - r->z[i]);
					if (far < least) {
						least = far;
						at = j;
					}
					j += std::max<size_t>(1, (size_t)((far - least) / (ROAD_STEP * 1.05)));
				}
				if (least > m->half_width + 20.0) {
					continue;
				}
				const size_t a = at > 0 ? at - 1 : 0, b = std::min(at + 1, last);
				const double dx = m->x[b] - m->x[a], dz = m->z[b] - m->z[a], l = std::hypot(dx, dz) + 1e-9;
				const double off = ((r->z[i] - m->z[at]) * dx - (r->x[i] - m->x[at]) * dz) / l;
				const double foot = std::fabs(off) - r->left[i] - r->verge_l[i]; // where the grass of the slip road ends
				const double step = std::fabs(r->y[i] - m->y[at] - m->bank[at] * off);
				const float most = (float)std::max(foot - std::max(2.5, step * 1.6), (double)m->half_width);
				std::vector<float> &side = off > 0.0 ? m->right : m->left;
				for (size_t j = a; j <= b; j++) {
					side[j] = std::min(side[j], most);
				}
			}
		}
	}
}

// A length of the motorway itself. gaps: where slip roads run beside it, as {from, to, side}.
void WorldGen::plan_piece(const Motorway &m, double d0, double d1, const NodeInfo &a, const NodeInfo &b, const std::vector<Lay> &lays, float limit, int number, MotorwayPlan &out) const {
	Road r;
	const int n = std::max(3, (int)std::lround((d1 - d0) / ROAD_STEP)) + 1;
	r.kind = 2;
	r.cls = 0;
	r.lanes = m.lanes;
	r.lane_width = LANE_WIDE;
	r.median = MEDIAN;
	r.half_width = m.edge();
	r.shoulder = m.shoulder;
	r.speed_limit = limit;
	r.name = 200000 + m.number;
	r.to_ci = r.to_cj = r.from_ci = r.from_cj = NOWHERE; // see plan_motorway
	const double edge = m.edge(), beside = edge + SLIP_HALF;
	for (int i = 0; i < n; i++) {
		const double d = lerp(d0, d1, (double)i / (n - 1));
		const CurvePoint c = m.at(d);
		r.x.push_back(c.x);
		r.z.push_back(c.z);
		r.y.push_back((float)c.y);
		r.bank.push_back((float)c.bank);
		const size_t near = std::min((size_t)std::lround(d / std::max(m.length / (double)(m.x.size() - 1), 1e-6)), m.x.size() - 1);
		r.bridge.push_back(m.bridge[near]);
		r.tunnel.push_back(m.tunnel[near]);
		r.inside.push_back(m.inside[near]);
		// The hard shoulder ends before a tunnel.
		double hard = m.shoulder;
		for (size_t q = near > 20 ? near - 20 : 0; q <= std::min(near + 20, m.x.size() - 1); q++) {
			if (m.tunnel[q]) {
				hard = std::min(hard, m.shoulder * smoothstep(3.0, 18.0, std::fabs((double)q - (double)near)));
			}
		}
		for (const Lay &j : lays) {
			const double u = j.reach - std::fabs(d - j.d); // metres past where the slip road begins
			// The middle of this piece decides on which side of the slip road's start it lies.
			const double um = j.reach - std::fabs((d0 + d1) * 0.5 - j.d);
			if (u >= -0.5 && um > 0.0 && u < j.reach - 20.0) {
				const double o = lerp(beside, AWAY, smoothstep(110.0, j.reach - j.flat, u));
				hard = std::min(hard, std::max(o - SLIP_HALF - 0.6 - edge, 0.0)); // more exactly in part_shoulders
			}
		}
		r.left.push_back((float)(edge + hard));
		r.right.push_back((float)(edge + hard));
	}
	for (RailCross c : m.crosses) {
		if (c.at >= d0 && c.at < d1) {
			c.at -= d0;
			r.crosses.push_back(c);
		}
	}
	r.a = a;
	r.b = b;
	finish_road(r, m, number, out);
}

void WorldGen::plan_motorway(int64_t si, int64_t sj, int dir, MotorwayPlan &out) const {
	const std::shared_ptr<const Motorway> mp = motorway(si, sj, dir);
	if (!mp) {
		return;
	}
	const Motorway &m = *mp;
	const Hub a = hub_at(si, sj), b = hub_at(si + DI[dir], sj + DJ[dir]);
	// Every road that crosses it, and how much is to be said for a junction there.
	struct Cross {
		const Road *raw;
		Crossing at;
		double worth;
	};
	std::vector<Cross> all;
	RawRoads hold; // every road that may come near it
	std::vector<std::array<int64_t, 3>> near;
	for (size_t i = 0; i < m.x.size(); i += 40) {
		const int64_t ci = ifloor(m.x[i] / CELL), cj = ifloor(m.z[i] / CELL);
		for (int64_t q = -2; q <= 1; q++) {
			for (int64_t p = -2; p <= 1; p++) {
				for (int64_t e = 0; e < 4; e++) {
					if (raw_reaches(ci + p, cj + q, (int)e, m.x[i], m.z[i], 400.0)) {
						near.push_back({ ci + p, cj + q, e });
					}
				}
			}
		}
	}
	std::sort(near.begin(), near.end());
	near.erase(std::unique(near.begin(), near.end()), near.end());
	raw_ahead(near);
	for (const auto &c : near) {
		hold.push_back(raw_road(c[0], c[1], (int)c[2]));
		const Road &r = *hold.back();
		for (const Crossing &x : r.crossings) {
			if (x.si == si && x.sj == sj && x.dir == dir) {
				double worth = hash01(seed, r.ci, r.cj, 1250 + r.dir) + (r.cls == 0 ? 2.0 : 0.0);
				for (const NodeInfo *n : { &r.a, &r.b }) {
					worth += n->type == 3 ? 3.0 : (n->type == 2 ? 1.5 : (n->type == 1 ? 0.3 : 0.0));
				}
				all.push_back({ &r, x, worth });
			}
		}
	}
	std::sort(all.begin(), all.end(), [](const Cross &p, const Cross &q) { return p.worth > q.worth; });
	auto on_road = [](const Road &r, double want) { // so many metres along a road
		double s = 0.0;
		size_t q = 0;
		for (; q + 2 < r.x.size(); q++) {
			const double l = std::hypot(r.x[q + 1] - r.x[q], r.z[q + 1] - r.z[q]);
			if (s + l >= want) {
				break;
			}
			s += l;
		}
		return road_curve(r, (double)q + clamp01((want - s) / std::max(std::hypot(r.x[q + 1] - r.x[q], r.z[q + 1] - r.z[q]), 1e-6)));
	};
	const double room_a = a.junction ? 1500.0 : (a.count == 1 ? 500.0 : 700.0), room_b = b.junction ? 1500.0 : (b.count == 1 ? 500.0 : 700.0);
	std::vector<Cross> chosen;
	for (const Cross &c : all) {
		if (!c.at.over || c.at.sine < 0.6 || c.raw->cls > 1 || c.at.along_m < room_a || c.at.along_m > m.length - room_b) {
			continue;
		}
		const double need = 300.0;
		if (c.at.along < need || c.raw->length - c.at.along < need) {
			continue;
		}
		bool good = true;
		for (const Cross &o : chosen) {
			good = good && std::fabs(o.at.along_m - c.at.along_m) > 1900.0;
		}
		for (const Cross &o : all) {
			good = good && (o.raw == c.raw || std::fabs(o.at.along_m - c.at.along_m) > 600.0);
		}
		for (double d = -SLIP - 40.0; d <= SLIP + 40.0 && good; d += 24.0) {
			const size_t i = std::min((size_t)std::max(std::lround((c.at.along_m + d) / std::max(m.length / (double)(m.x.size() - 1), 1e-6)), 0L), m.x.size() - 1);
			good = !m.bridge[i] && !m.tunnel[i];
		}
		if (!good) {
			continue;
		}
		// Its slip roads have to be gentle enough: from the level and the slope of the motorway to the roundabouts.
		for (int e = 0; e < 4; e++) {
			const double level = on_road(*c.raw, c.at.along + (e & 1 ? 1.0 : -1.0) * AWAY / c.at.sine).y, way = e & 2 ? 1.0 : -1.0;
			const CurvePoint p = m.at(c.at.along_m + way * (SLIP - 110.0));
			const double reach = SLIP - 150.0 - AWAY * std::sqrt(1.0 - c.at.sine * c.at.sine) / c.at.sine, rise = (level - p.y) / reach, start = -way * p.grade;
			for (double t = 0.1; t < 1.0; t += 0.1) {
				good = good && std::fabs(rise * 6.0 * (t - t * t) + start * (3.0 * t * t - 4.0 * t + 1.0)) < 0.076;
			}
		}
		if (!good) {
			continue;
		}
		// Dry ground all round, and no other road where its slip roads go.
		const CurvePoint mid = m.at(c.at.along_m);
		for (double d = -SLIP; d <= SLIP && good; d += 60.0) {
			for (double o : { -1.1, -0.6, 0.6, 1.1 }) {
				const double x = mid.x + mid.tx * d - mid.tz * o * AWAY, z = mid.z + mid.tz * d + mid.tx * o * AWAY;
				const double h = base_height(x, z);
				good = good && h > 1.5 && !too_wet(*land, x, z, h, 25.0);
			}
		}
		for (const auto &r : hold) {
			if (!good || r.get() == c.raw) {
				continue;
			}
			for (size_t i = 0; i < r->x.size() && good; i += 6) {
				const double dx = r->x[i] - mid.x, dz = r->z[i] - mid.z;
				good = std::fabs(dx * mid.tx + dz * mid.tz) > SLIP + 60.0 || std::fabs(dx * -mid.tz + dz * mid.tx) > AWAY + 60.0;
			}
		}
		good = good && !rail_in_box(mid.x, mid.z, mid.tx, mid.tz, SLIP + 60.0, AWAY + 60.0);
		if (good) {
			chosen.push_back(c);
		}
	}
	std::sort(chosen.begin(), chosen.end(), [](const Cross &p, const Cross &q) { return p.at.along_m < q.at.along_m; });

	// Where it runs from and to. Without anywhere to go beyond its last junction it ends there.
	double from = a.junction ? SLIP : 0.0, to = m.length - (b.junction ? SLIP : 0.0);
	const bool ends_a = a.junction && dir % 2 != a.through % 2 && a.through < 4, ends_b = b.junction && dir % 2 != b.through % 2 && b.through < 4;
	if (ends_a) {
		from = AWAY;
	}
	if (ends_b) {
		to = m.length - AWAY;
	}
	std::vector<double> js;
	for (const Cross &c : chosen) {
		js.push_back(c.at.along_m);
	}
	std::vector<Lay> lays;
	for (double j : js) {
		lays.push_back({ j, SLIP, 40.0 });
	}
	const bool dead_a = a.count == 1, dead_b = b.count == 1;
	if ((dead_a && js.empty()) || (dead_b && js.empty()) || (dead_a && dead_b && js.size() < 2)) {
		return; // it would lead nowhere
	}
	if (dead_a) {
		from = js.front() + SLIP;
	}
	if (dead_b) {
		to = js.back() - SLIP;
	}
	// Services, one pair on each motorway where there is a level stretch with room for them.
	double serve = -1.0, ease = 1e9;
	for (double d = from + SERVE + 700.0; d < to - SERVE - 700.0; d += 60.0) {
		bool good = true;
		for (const Cross &o : all) {
			good = good && std::fabs(o.at.along_m - d) > SERVE + 80.0;
		}
		for (double j : js) {
			good = good && std::fabs(j - d) > SERVE + SLIP + 500.0;
		}
		double effort = std::fabs(m.at(d + SERVE_FLAT).y - m.at(d - SERVE_FLAT).y) * 2.0 + std::fabs(m.at(d).bank) * 300.0 + std::fabs(d - (from + to) * 0.5) * 0.002;
		if (!good || effort > ease || effort > 24.0) {
			continue;
		}
		for (double q = -SERVE; q <= SERVE && good; q += 45.0) {
			const CurvePoint c = m.at(d + q);
			const size_t i = std::min((size_t)std::max(std::lround((d + q) / std::max(m.length / (double)(m.x.size() - 1), 1e-6)), 0L), m.x.size() - 1);
			good = !m.bridge[i] && !m.tunnel[i];
			for (double o : { -160.0, -95.0, -AWAY, AWAY, 95.0, 160.0 }) {
				if (!good || (std::fabs(o) > AWAY && std::fabs(q) > SERVE_FLAT + 50.0)) {
					continue;
				}
				const double x = c.x - c.tz * o, z = c.z + c.tx * o, h = base_height(x, z);
				good = !is_wet(x, z, h) && std::fabs(h - c.y) < 11.0;
				effort += std::fabs(h - c.y) * 0.06;
			}
		}
		const CurvePoint mid = m.at(d);
		good = good && effort < ease && !rail_in_box(mid.x, mid.z, mid.tx, mid.tz, SERVE + 60.0, 260.0);
		for (const auto &r : hold) {
			for (size_t i = 0; i < r->x.size() && good; i += 6) {
				const double dx = r->x[i] - mid.x, dz = r->z[i] - mid.z;
				good = std::fabs(dx * mid.tx + dz * mid.tz) > SERVE + 60.0 || std::fabs(dx * -mid.tz + dz * mid.tx) > 260.0;
			}
		}
		if (good && effort < ease) {
			ease = effort;
			serve = d;
		}
	}
	if (serve > 0.0) {
		lays.push_back({ serve, SERVE, SERVE_FLAT });
	}

	// --- Nodes: the ends, where slip roads join, and joints between.
	int nodes = 0, roads = 0;
	struct Stop {
		double d;
		NodeInfo node;
	};
	std::vector<Stop> stops;
	auto merge = [&](double d) {
		const CurvePoint c = m.at(d);
		NodeInfo n = motorway_node(m, nodes++, c.x, c.z, c.y);
		n.gx = c.tx * c.grade - c.tz * c.bank;
		n.gz = c.tz * c.grade + c.tx * c.bank;
		return n;
	};
	auto hub_node = [&](const Hub &h, bool first) {
		// A node that belongs to the plan of the hub: the same place, worked out the same way.
		const std::shared_ptr<const MotorwayPlan> plan = motorway_plan(h.si, h.sj, 2);
		NodeInfo best;
		const double x = first ? m.at(from).x : m.at(to).x, z = first ? m.at(from).z : m.at(to).z;
		double least = 1e18;
		for (const NodeInfo &n : plan->nodes) {
			const double d = std::hypot(n.x - x, n.z - z);
			if (d < least && (n.control == town::ROUNDABOUT) == (first ? ends_a : ends_b)) {
				least = d;
				best = n;
			}
		}
		best.arms.clear();
		return best;
	};
	stops.push_back({ from, dead_a ? merge(from) : hub_node(a, true) });
	for (size_t i = 0; i < chosen.size(); i++) {
		const double d = js[i];
		if (!(dead_a && i == 0)) {
			stops.push_back({ d - SLIP, merge(d - SLIP) });
		}
		if (!(dead_b && i + 1 == chosen.size())) {
			if (!(dead_a && i == 0)) {
				stops.push_back({ d + SLIP, merge(d + SLIP) });
			}
		}
	}
	if (!dead_b) {
		stops.push_back({ to, hub_node(b, false) });
	}
	NodeInfo leave, join;
	if (serve > 0.0) {
		leave = merge(serve - SERVE);
		join = merge(serve + SERVE);
		size_t q = 0;
		while (q < stops.size() && stops[q].d < serve) {
			q++;
		}
		stops.insert(stops.begin() + (long)q, { { serve - SERVE, leave }, { serve + SERVE, join } });
	}
	// Joints, so that no piece is too long for the squares in which the world is loaded; and
	// one half a kilometre before a roundabout, from where the limit is lower.
	std::vector<Stop> full;
	for (size_t i = 0; i < stops.size(); i++) {
		if (i > 0) {
			std::vector<double> cuts;
			double d0 = stops[i - 1].d, d1 = stops[i].d;
			const bool slow0 = i == 1 && ends_a, slow1 = i + 1 == stops.size() && ends_b;
			if (slow0 && d1 - d0 > 900.0) {
				cuts.push_back(d0 += 520.0);
			}
			if (slow1 && d1 - d0 > 900.0) {
				d1 -= 520.0;
			}
			const int parts = (int)std::ceil((d1 - d0) / JOINT);
			for (int q = 1; q < parts; q++) {
				cuts.push_back(lerp(d0, d1, (double)q / parts));
			}
			if (slow1 && d1 < stops[i].d - 1.0) {
				cuts.push_back(d1);
			}
			for (double c : cuts) {
				full.push_back({ c, merge(c) });
			}
		}
		full.push_back(stops[i]);
	}
	const float limit = m.lanes >= 3 ? 130.0f : 120.0f;
	for (size_t i = 0; i + 1 < full.size(); i++) {
		const bool slow = (i == 0 && ends_a) || (i + 2 == full.size() && ends_b);
		plan_piece(m, full[i].d, full[i + 1].d, full[i].node, full[i + 1].node, lays, slow ? 80.0f : limit, roads++, out);
		// Where it leads, on and back: the largest place on the roads that its next junctions lead to.
		const double middle = (full[i].d + full[i + 1].d) * 0.5;
		double most[2] = { -1e18, -1e18 };
		Road &r = *out.roads.back();
		// Past a junction, not the places it leads to itself: whoever wants to go there leaves here.
		const Cross *own = nullptr;
		for (const Cross &c : chosen) {
			own = c.at.along_m > full[i].d && c.at.along_m < full[i + 1].d ? &c : own;
		}
		for (const Cross &c : chosen) {
			if (&c == own) {
				continue;
			}
			const bool on = c.at.along_m > middle;
			for (const NodeInfo *o : { &c.raw->a, &c.raw->b }) {
				const CurvePoint here = m.at(middle), exit = m.at(c.at.along_m);
				const double on_way = std::fabs(c.at.along_m - middle), after = std::hypot(o->x - exit.x, o->z - exit.z), worth = o->type * 6000.0 - after - on_way * 0.25;
				// Not one that this way only leads past, or away from.
				if (on_way + after > std::hypot(o->x - here.x, o->z - here.z) * 1.5 + 600.0) {
					continue;
				}
				if (own && ((o->ci == own->raw->a.ci && o->cj == own->raw->a.cj) || (o->ci == own->raw->b.ci && o->cj == own->raw->b.cj))) {
					continue;
				}
				if (o->exists && o->type >= 1 && o->type <= 3 && worth > most[on]) {
					most[on] = worth;
					(on ? r.to_ci : r.from_ci) = o->ci;
					(on ? r.to_cj : r.from_cj) = o->cj;
				}
			}
		}
	}
	for (const Stop &s : full) {
		if (s.node.ci == ifloor(s.node.x / CELL) && s.node.k >= motorway_base(s.node.ci, s.node.cj, si, sj, dir) && s.node.k < motorway_base(s.node.ci, s.node.cj, si, sj, dir) + 512) {
			out.nodes.push_back(s.node);
		}
	}

	if (serve > 0.0) {
		plan_services(m, serve, leave, join, roads, out);
		roads += 2;
	}

	// --- Junctions.
	for (size_t i = 0; i < chosen.size(); i++) {
		const Cross &c = chosen[i];
		const CurvePoint mid = m.at(c.at.along_m);
		Interchange x;
		x.ci = c.raw->ci;
		x.cj = c.raw->cj;
		x.dir = c.raw->dir;
		const double reach = AWAY / c.at.sine;
		x.s0 = c.at.along - reach;
		x.s1 = c.at.along + reach;
		NodeInfo ring[2];
		for (int e = 0; e < 2; e++) {
			const CurvePoint p = on_road(*c.raw, e == 0 ? x.s0 : x.s1);
			ring[e] = motorway_node(m, nodes++, p.x, p.z, p.y);
			ring[e].control = town::ROUNDABOUT;
			ring[e].ring = 18.0;
			ring[e].core = 21.8;
			ring[e].radius = 29.0f;
		}
		x.a = ring[0];
		x.b = ring[1];
		const double across = (ring[1].x - ring[0].x) * -mid.tz + (ring[1].z - ring[0].z) * mid.tx;
		NodeInfo ends[2];
		for (const Stop &q : full) {
			if (std::fabs(q.d - (c.at.along_m - SLIP)) < 0.5) {
				ends[0] = q.node;
			}
			if (std::fabs(q.d - (c.at.along_m + SLIP)) < 0.5) {
				ends[1] = q.node;
			}
		}
		out.nodes.push_back(ring[0]);
		out.nodes.push_back(ring[1]);
		const size_t was = out.roads.size();
		plan_slips(m, c.at.along_m, ends, across > 0.0 ? ring[0] : ring[1], across > 0.0 ? ring[1] : ring[0], roads, out);
		roads += 4;
		// At the very end of a motorway only the slip roads that lead to and from it are there.
		if (!ends[0].exists || !ends[1].exists) {
			for (size_t q = out.roads.size(); q-- > was;) {
				if (!out.roads[q]->a.exists || !out.roads[q]->b.exists) {
					out.roads.erase(out.roads.begin() + (long)q);
				}
			}
		}
		out.junctions.push_back(x);
	}
	part_shoulders(out);
}

// Where motorways meet.
void WorldGen::plan_hub(int64_t si, int64_t sj, MotorwayPlan &out) const {
	const Hub h = hub_at(si, sj);
	if (!h.exists || h.count < 2) {
		return;
	}
	Motorway m; // the straight that runs through it
	m.si = si;
	m.sj = sj;
	m.dir = 2;
	if (!h.junction) {
		NodeInfo n = motorway_node(m, 0, h.x, h.z, h.y);
		out.nodes.push_back(n);
		return;
	}
	const int along = h.through; // the way it runs: 0 east, 1 south
	const std::shared_ptr<const Motorway> on = motorway(si, sj, along), back = motorway(si - DI[along], sj - DJ[along], along);
	if (!on || !back) {
		return;
	}
	const Motorway &wider = on->lanes > back->lanes ? *on : *back;
	m.lanes = wider.lanes;
	m.number = on->number;
	const double ux = std::cos(h.angle[along]), uz = std::sin(h.angle[along]);
	const int half = (int)std::lround(SLIP / ROAD_STEP);
	for (int i = -half; i <= half; i++) {
		m.x.push_back(h.x + ux * i * ROAD_STEP);
		m.z.push_back(h.z + uz * i * ROAD_STEP);
		m.y.push_back((float)h.y);
		m.bank.push_back(0.0f);
		m.bridge.push_back(0);
		m.s.push_back((i + half) * ROAD_STEP);
	}
	m.tunnel.assign(m.s.size(), 0);
	m.inside.assign(m.s.size(), 0.0f);
	m.length = m.s.back();
	const double d = m.length * 0.5;
	NodeInfo ends[2] = { motorway_node(m, 0, m.x.front(), m.z.front(), h.y), motorway_node(m, 1, m.x.back(), m.z.back(), h.y) };
	NodeInfo ring[2];
	for (int e = 0; e < 2; e++) {
		const double o = e == 0 ? -AWAY : AWAY;
		ring[e] = motorway_node(m, 2 + e, h.x - uz * o, h.z + ux * o, h.y + CLEAR);
		ring[e].control = town::ROUNDABOUT;
		ring[e].ring = 22.0;
		ring[e].core = 25.8;
		ring[e].radius = 34.0f;
	}
	for (const NodeInfo &n : { ends[0], ends[1], ring[0], ring[1] }) {
		out.nodes.push_back(n);
	}
	plan_piece(m, 0.0, m.length, ends[0], ends[1], std::vector<Lay>{ Lay{ d, SLIP, 40.0 } }, 120.0f, 0, out);
	plan_slips(m, d, ends, ring[0], ring[1], 1, out);
	part_shoulders(out);
	// The bridge from one roundabout to the other.
	Road r;
	r.kind = 0;
	r.cls = 0;
	r.lanes = 1;
	r.lane_width = 4.2;
	r.half_width = 4.2;
	r.speed_limit = 60.0f;
	const int n = (int)std::lround(AWAY * 2.0 / ROAD_STEP) + 1;
	for (int i = 0; i < n; i++) {
		const double o = lerp(-AWAY, AWAY, (double)i / (n - 1));
		r.x.push_back(h.x - uz * o);
		r.z.push_back(h.z + ux * o);
		r.y.push_back((float)(h.y + CLEAR));
		r.bank.push_back(0.0f);
		r.bridge.push_back(std::fabs(o) < m.edge() + m.shoulder + 9.0); // as far as the bridges of other roads reach
	}
	r.a = ring[0];
	r.b = ring[1];
	// The motorway that crosses goes on beyond the two roundabouts, so its number runs over the bridge.
	const int across = 1 - along;
	const std::shared_ptr<const Motorway> on_there = motorway(si, sj, across), back_there = motorway(si - DI[across], sj - DJ[across], across);
	if (on_there && back_there && on_there->number == back_there->number) {
		r.name = 200000 + on_there->number;
	}
	finish_road(r, m, 5, out);
}

// Lifts a road over every motorway in its way, with ramps that it can climb.
void WorldGen::bridge_motorways(Road &road, std::vector<double> &y, const std::vector<double> &s, const std::vector<std::shared_ptr<const Motorway>> &near, double gmax) const {
	const size_t n = road.x.size();
	struct Hold {
		double s, y, flat;
	};
	std::vector<Hold> holds;
	for (const auto &mp : near) {
		const Motorway &m = *mp;
		for (size_t j = 0; j + 1 < m.x.size(); j += 4) {
			const size_t j1 = std::min(j + 4, m.x.size() - 1);
			const double ax = m.x[j], az = m.z[j], bx = m.x[j1] - ax, bz = m.z[j1] - az;
			if (ax < std::min(road.a.x, road.b.x) - ROAD_MARGIN * 2.0 || ax > std::max(road.a.x, road.b.x) + ROAD_MARGIN * 2.0 || az < std::min(road.a.z, road.b.z) - ROAD_MARGIN * 2.0 || az > std::max(road.a.z, road.b.z) + ROAD_MARGIN * 2.0) {
				continue;
			}
			for (size_t i = 0; i + 1 < n; i++) {
				const double cx = road.x[i] - ax, cz = road.z[i] - az;
				if (cx * cx + cz * cz > 60.0 * 60.0) {
					continue;
				}
				const double dx = road.x[i + 1] - road.x[i], dz = road.z[i + 1] - road.z[i];
				const double k = bx * dz - bz * dx;
				if (std::fabs(k) < 1e-9) {
					continue;
				}
				const double t = (cx * dz - cz * dx) / k, u = (cx * bz - cz * bx) / k;
				if (t < 0.0 || t >= 1.0 || u < 0.0 || u >= 1.0) {
					continue;
				}
				Crossing c;
				c.si = m.si;
				c.sj = m.sj;
				c.dir = m.dir;
				c.along = lerp(s[i], s[i + 1], u);
				c.along_m = lerp(m.s[j], m.s[j1], t);
				c.sine = std::max(std::fabs(k) / (std::hypot(bx, bz) * std::hypot(dx, dz) + 1e-9), 0.25);
				const double my = lerp((double)m.y[j], (double)m.y[j1], t), ry = lerp(y[i], y[i + 1], u);
				if (m.tunnel[j] && m.tunnel[j1]) {
					// Over a tunnel, or far below one, a road goes its own way.
					if (ry < my + TUNNEL_ROOF + 2.0 && ry > my - 14.0) {
						holds.push_back({ c.along, my + TUNNEL_ROOF + 2.0, (m.edge() + 8.0) / c.sine });
					}
					continue;
				}
				c.over = !(m.bridge[j] && m.bridge[j1] && my - ry > 6.4);
				road.crossings.push_back(c);
				if (c.over) {
					holds.push_back({ c.along, std::clamp(ry, my + CLEAR, my + CLEAR + 4.0), road.cls == 2 ? (m.edge() + 12.0) / c.sine : (AWAY + 34.0) / c.sine });
				}
			}
		}
	}
	if (holds.empty()) {
		return;
	}
	auto press = [&](double slack) {
		for (const Hold &h : holds) {
			for (size_t i = 0; i < n; i++) {
				const double d = std::fabs(s[i] - h.s) - h.flat;
				if (d <= 0.0) {
					y[i] = h.y;
					continue;
				}
				// Steep enough to be down again by the end of the road.
				const double run = std::max((s[i] < h.s ? h.s : road.length - h.s) - h.flat - 40.0, 40.0);
				const double g = std::max(gmax, std::fabs(h.y - (s[i] < h.s ? road.a.y : road.b.y)) / run) * slack;
				y[i] = std::clamp(y[i], h.y - g * d, h.y + g * d);
			}
		}
	};
	press(0.9);
	std::vector<double> t(n);
	for (int pass = 0; pass < 3; pass++) {
		for (size_t i = 0; i < n; i++) {
			double sum = 0.0, weight = 0.0;
			for (int k = -5; k <= 5; k++) {
				const int64_t j = std::clamp<int64_t>((int64_t)i + k, 0, (int64_t)n - 1);
				const double w = 6.0 - std::abs(k);
				sum += y[(size_t)j] * w;
				weight += w;
			}
			t[i] = sum / weight;
		}
		y = t;
		for (const Hold &h : holds) {
			for (size_t i = 0; i < n; i++) {
				if (std::fabs(s[i] - h.s) < h.flat - 24.0) {
					y[i] = h.y;
				}
			}
		}
	}
	for (size_t i = 0; i < n; i++) {
		y[i] = lerp((double)road.a.y, y[i], smoothstep(road.a.radius + 3.0, road.a.radius + 60.0, s[i]));
		y[i] = lerp((double)road.b.y, y[i], smoothstep(road.b.radius + 3.0, road.b.radius + 60.0, road.length - s[i]));
	}
}

// Puts the roads and nodes of the motorway net that a cell owns into it.
void WorldGen::add_motorways(int64_t ci, int64_t cj, Cell &out) const {
	const double x0 = ci * CELL - 1300.0, z0 = cj * CELL - 1300.0, x1 = (ci + 1) * CELL + 1300.0, z1 = (cj + 1) * CELL + 1300.0;
	std::vector<std::shared_ptr<const MotorwayPlan>> plans;
	std::vector<std::pair<int64_t, int64_t>> hubs;
	const std::vector<std::shared_ptr<const Motorway>> ways = motorways_in(x0, z0, x1, z1);
	together(ways.size(), [&](size_t i) { motorway_plan(ways[i]->si, ways[i]->sj, ways[i]->dir); });
	for (const auto &m : ways) {
		plans.push_back(motorway_plan(m->si, m->sj, m->dir));
		hubs.push_back({ m->si, m->sj });
		hubs.push_back({ m->si + DI[m->dir], m->sj + DJ[m->dir] });
	}
	std::sort(hubs.begin(), hubs.end());
	hubs.erase(std::unique(hubs.begin(), hubs.end()), hubs.end());
	for (const auto &h : hubs) {
		plans.push_back(motorway_plan(h.first, h.second, 2));
	}
	const size_t first = out.nodes.size();
	for (const auto &p : plans) {
		for (const NodeInfo &n : p->nodes) {
			if (n.ci == ci && n.cj == cj) {
				out.nodes.push_back(std::make_unique<NodeInfo>(n));
			}
		}
		for (const auto &r : p->roads) {
			if (r->ci == ci && r->cj == cj) {
				out.roads.push_back(std::make_unique<Road>(*r));
			}
		}
		for (const auto &s : p->services) {
			if (s->middle.ci == ci && s->middle.cj == cj) {
				out.services.push_back(s);
			}
		}
	}
	for (size_t i = first; i < out.nodes.size(); i++) {
		NodeInfo &n = *out.nodes[i];
		auto is = [&](const NodeInfo &o) { return o.ci == n.ci && o.cj == n.cj && o.k == n.k; };
		for (const auto &p : plans) {
			for (const auto &r : p->roads) {
				if (is(r->a)) {
					n.arms.push_back({ r->ci, r->cj, r->dir, true });
				}
				if (is(r->b)) {
					n.arms.push_back({ r->ci, r->cj, r->dir, false });
				}
			}
			for (const Interchange &x : p->junctions) {
				for (int e = 0; e < 2; e++) {
					if (is(e == 0 ? x.a : x.b)) {
						const std::vector<Part> parts = raw_parts(x.ci, x.cj, x.dir);
						const double at = e == 0 ? x.s0 : x.s1;
						for (size_t q = 0; q < parts.size(); q++) {
							if (std::fabs(parts[q].s0 - at) < 0.01) {
								n.arms.push_back({ x.ci, x.cj, x.dir + 4 * (int)q, true });
							}
							if (std::fabs(parts[q].s1 - at) < 0.01) {
								n.arms.push_back({ x.ci, x.cj, x.dir + 4 * (int)q, false });
							}
						}
					}
				}
			}
		}
	}
}

// The ways a road between two cells is parted: by a hamlet, and by the roundabouts of a motorway junction.
std::vector<WorldGen::Part> WorldGen::raw_parts(int64_t ci, int64_t cj, int dir) const {
	std::vector<Part> out;
	const std::shared_ptr<const Road> raw = raw_road(ci, cj, dir);
	if (!raw) {
		return out;
	}
	auto add = [&](double s, int what) {
		if (!out.empty()) {
			out.back().s1 = s;
			out.back().last = what;
		}
	};
	struct Mark {
		double s;
		int what; // 1 at a hamlet, 2 at a junction's near side, 3 at its far side
		const Interchange *x;
	};
	std::vector<Mark> marks;
	std::vector<std::shared_ptr<const MotorwayPlan>> plans;
	for (const Crossing &c : raw->crossings) {
		plans.push_back(motorway_plan(c.si, c.sj, c.dir));
		for (const Interchange &x : plans.back()->junctions) {
			if (x.ci == ci && x.cj == cj && x.dir == dir && std::fabs((x.s0 + x.s1) * 0.5 - c.along) < 1.0) {
				marks.push_back({ x.s0, 2, &x });
				marks.push_back({ x.s1, 3, &x });
			}
		}
	}
	const std::shared_ptr<const Settlements> places = settlements(ci, cj);
	const Settlement *hamlet = (*places)[(size_t)dir + 1].get();
	if (hamlet) {
		marks.push_back({ hamlet->ways[0].at, 1, nullptr });
	}
	std::sort(marks.begin(), marks.end(), [](const Mark &a, const Mark &b) { return a.s < b.s; });
	Part p;
	p.s0 = 0.0;
	p.first = 0;
	out.push_back(p);
	for (const Mark &k : marks) {
		add(k.s, k.what);
		if (k.x) {
			out.back().b = k.what == 2 ? k.x->a : k.x->b;
		}
		Part q;
		q.s0 = k.s;
		q.first = k.what;
		if (k.x) {
			q.a = k.what == 2 ? k.x->a : k.x->b;
		}
		out.push_back(q);
	}
	out.back().s1 = raw->length;
	out.back().last = 0;
	return out;
}

// The number of the part of a road that has an end of this kind: what as in raw_parts, 0 for
// the outer ends; starts: whether the part begins there.
int WorldGen::part_number(int64_t ci, int64_t cj, int dir, int what, bool starts) const {
	const std::vector<Part> parts = raw_parts(ci, cj, dir);
	for (size_t i = 0; i < parts.size(); i++) {
		if ((starts ? parts[i].first : parts[i].last) == what && (what != 0 || (starts ? i == 0 : i + 1 == parts.size()))) {
			return dir + 4 * (int)i;
		}
	}
	return dir;
}

} // namespace godot
