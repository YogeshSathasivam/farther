// From raw roads and plans of settlements to the network that is driven on:
// roads cut where streets meet them, junctions, streets, lots and facilities,
// each owned by one cell, and the indexes that find them by place.
//
// Every step is a pure function of the seed and of steps before it, so the
// order in which cells are asked for never matters:
//   nodes -> raw roads between them -> plans of settlements -> cells.

#include "world_gen.h"
#include "world_rivers.h"

#include "../util/noise.h"

#include <chrono> // TEMPORARY
#include <cstdio> // TEMPORARY
#include <algorithm>
#include <atomic>
#include <cmath>
#include <mutex>
#include <thread>

using namespace fnoise;

namespace godot {

namespace {

const int DI[4] = { 1, 0, 1, 1 };
const int DJ[4] = { 0, 1, 1, -1 };

inline int64_t ifloor(double v) { return (int64_t)std::floor(v); }

} // namespace

// Whether water stands or runs here. The only place where streets and lots ask.
bool WorldGen::is_wet(double x, double z, double h) const {
	return h < 1.5 || too_wet(*land, x, z, h + 0.7, 12.0);
}

// ---------------------------------------------------------------------------
// Nodes
// ---------------------------------------------------------------------------

WorldGen::NodeInfo WorldGen::node_first(int64_t ci, int64_t cj) const {
	const uint64_t k = key(ci, cj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = node_cache.find(k);
		if (it != node_cache.end()) {
			return it->second;
		}
	}
	NodeInfo n = node_at(ci, cj);
	std::unique_lock<QuickLock> lock(steps_mtx);
	return node_cache.emplace(k, n).first->second;
}

// A cell's main node, once its neighbours have had their say: no two cities
// are neighbours, and what lies beside a city is no more than a village.
WorldGen::NodeInfo WorldGen::place_at(int64_t ci, int64_t cj) const {
	NodeInfo n = node_first(ci, cj);
	if (!n.exists || n.type < 2 || n.type > 3) {
		return n;
	}
	auto beaten = [&](int64_t i, int64_t j, double mine) {
		for (int64_t b = j - 1; b <= j + 1; b++) {
			for (int64_t a = i - 1; a <= i + 1; a++) {
				if (a == i && b == j) {
					continue;
				}
				NodeInfo o = node_first(a, b);
				if (o.exists && o.type == 3 && hash01(seed, a, b, 8) > mine) {
					return true;
				}
			}
		}
		return false;
	};
	if (n.type == 3) {
		if (beaten(ci, cj, hash01(seed, ci, cj, 8))) {
			n.type = 1;
		}
		return n;
	}
	for (int64_t b = cj - 1; b <= cj + 1; b++) {
		for (int64_t a = ci - 1; a <= ci + 1; a++) {
			NodeInfo o = node_first(a, b);
			if (o.exists && o.type == 3 && !beaten(a, b, hash01(seed, a, b, 8))) {
				n.type = 1;
				return n;
			}
		}
	}
	return n;
}

double WorldGen::place_radius(int64_t ci, int64_t cj, const NodeInfo &n) const {
	if (!n.exists || n.type < 1 || n.type > 3) {
		return 0.0;
	}
	auto wish = [&](const NodeInfo &o, int64_t i, int64_t j) {
		double r = hash01(seed, i, j, 11);
		return o.type == 3 ? 820.0 + 330.0 * r : (o.type == 2 ? 400.0 + 200.0 * r : 150.0 + 110.0 * r);
	};
	double mine = wish(n, ci, cj);
	for (int64_t b = cj - 1; b <= cj + 1; b++) {
		for (int64_t a = ci - 1; a <= ci + 1; a++) {
			if (a == ci && b == cj) {
				continue;
			}
			NodeInfo o = place_at(a, b);
			if (o.exists && o.type >= 1 && o.type <= 3) {
				double w = wish(o, a, b), gap = std::hypot(o.x - n.x, o.z - n.z) - 260.0;
				mine = std::min(mine, gap * w / (w + mine) < 0.0 ? 100.0 : gap * mine / (w + mine) / 1.25);
			}
		}
	}
	return std::max(mine, 100.0);
}

int WorldGen::road_class(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const {
	double r = hash01(seed, ci, cj, 220 + dir);
	bool city = a.type == 3 || b.type == 3, urban = a.type >= 2 || b.type >= 2;
	if (r < 0.26 || (urban && a.type != 4 && b.type != 4 && r < 0.55) || (city && r < 0.8)) {
		return 0;
	}
	return r < 0.82 || city ? 1 : 2;
}

// ---------------------------------------------------------------------------
// Raw roads
// ---------------------------------------------------------------------------

// A road as it would run without any railway: stations are put beside these. Null when there is none.
std::shared_ptr<const WorldGen::Road> WorldGen::plain_road(int64_t ci, int64_t cj, int dir) const {
	const uint64_t k = key(ci, cj);
	auto &cache = plain_cache[dir];
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = cache.find(k);
		if (it != cache.end()) {
			return it->second;
		}
	}
	if (!plain_made[dir].claim(k)) {
		return plain_road(ci, cj, dir); // another thread has just made it
	}
	std::shared_ptr<const Road> made;
	NodeInfo a, b;
	if (edge_exists(ci, cj, dir, a, b)) {
		seat_node(a);
		seat_node(b);
		made = generate_road(ci, cj, dir, a, b);
	}
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		made = cache.emplace(k, made).first->second;
	}
	plain_made[dir].done(k);
	return made;
}

// One at a time: whoever needs a single road should not wait for its neighbours.
std::shared_ptr<const WorldGen::Road> WorldGen::raw_road(int64_t ci, int64_t cj, int dir) const {
	const uint64_t k = key(ci, cj);
	auto &cache = raw_cache[dir];
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = cache.find(k);
		if (it != cache.end()) {
			return it->second;
		}
	}
	if (!raw_made[dir].claim(k)) {
		return raw_road(ci, cj, dir); // another thread has just made it
	}
	std::shared_ptr<const Road> made = plain_road(ci, cj, dir);
	// Another way round a railway only where that is clearly better.
	const double clash = made ? rail_clash(*made) : 0.0;
	bool set = false; // whether its heights go by the motorways as they are with railways
	if (clash > 0.0) {
		std::shared_ptr<const Road> other = generate_road(ci, cj, dir, made->a, made->b, true, made.get());
		const double left = rail_clash(*other);
		if (getenv("RAIL_WHY")) fprintf(stderr, "REROUTE %d %d %d from %.2f to %.2f\n", (int)ci, (int)cj, dir, clash, left); // TEMPORARY
		if (left < clash * 0.6) {
			made = other;
			set = true;
		}
	}
	// Where a motorway it crosses had to rise over a railway, or its bridge over one is near, it needs other heights.
	for (size_t i = 0; made && !set && i < made->crossings.size(); i++) {
		const Crossing &c = made->crossings[i];
		const std::shared_ptr<const Motorway> now = motorway(c.si, c.sj, c.dir), was = laid_motorway(c.si, c.sj, c.dir);
		const size_t at = std::min((size_t)std::lround(c.along_m / std::max(now->length / (double)(now->x.size() - 1), 1e-6)), now->x.size() - 1);
		if (now != was && (std::fabs(now->y[at] - was->y[at]) > 0.005f || now->bridge[at] != was->bridge[at] || now->tunnel[at] != was->tunnel[at])) {
			made = generate_road(ci, cj, dir, made->a, made->b, true);
			set = true;
		}
	}
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		made = cache.emplace(k, made).first->second;
	}
	raw_made[dir].done(k);
	return made;
}

// Does several pieces of work that do not depend on each other, on up to four threads where there are cores to spare.
void WorldGen::together(size_t count, const std::function<void(size_t)> &work) {
	std::atomic<size_t> turn{ 0 };
	auto run = [&]() {
		for (size_t i = turn.fetch_add(1); i < count; i = turn.fetch_add(1)) {
			work(i);
		}
	};
	const size_t hands = count < 2 ? 0 : std::min<size_t>({ count - 1, std::max(1u, std::thread::hardware_concurrency() / 2) - 1, 3 });
	std::vector<std::thread> help;
	for (size_t t = 0; t < hands; t++) {
		help.emplace_back(run);
	}
	run();
	for (std::thread &t : help) {
		t.join();
	}
}

// Lays out several roads that are about to be needed, with other threads helping where there are cores to spare.
void WorldGen::raw_ahead(std::vector<std::array<int64_t, 3>> want) const {
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		want.erase(std::remove_if(want.begin(), want.end(), [&](const std::array<int64_t, 3> &w) {
			const auto &cache = raw_cache[w[2]];
			return cache.find(key(w[0], w[1])) != cache.end();
		}), want.end());
	}
	if (want.size() < 2) {
		return; // whoever wants it makes it
	}
	together(want.size(), [&](size_t i) { raw_road(want[i][0], want[i][1], (int)want[i][2]); });
}

// Where easing its ends did not move a road, it stays the raw one in all else too: its heights, bridges and
// tunnels. In between it comes from the one height to the other by degrees.
void WorldGen::keep_unmoved(Road &r, const Road &raw, const Ease &ease) {
	const int n = (int)r.x.size(), m = (int)raw.x.size(), shift = ease.far_a > 0 ? ease.was_a - ease.far_a : 0;
	auto take = [&](int i, int from) {
		r.y[i] = raw.y[from];
		r.bank[i] = raw.bank[from];
		r.drop_l[i] = raw.drop_l[from];
		r.drop_r[i] = raw.drop_r[from];
		r.bridge[i] = raw.bridge[from];
		r.tunnel[i] = raw.tunnel[from];
	};
	auto window = [&](int i0, int i1, int raw0, int raw1) { // moved between these two, and the same points of the raw road
		const double d0 = raw.y[raw0] - r.y[i0], d1 = raw.y[raw1] - r.y[i1], run = i1 - i0;
		const double g0 = (raw.y[raw0] - raw.y[raw0 - 1]) - (r.y[i0 + 1] - r.y[i0]), g1 = (raw.y[raw1 + 1] - raw.y[raw1]) - (r.y[i1] - r.y[i1 - 1]);
		for (int i = i0 + 1; i < i1; i++) {
			const double t = (i - i0) / run, t2 = t * t, t3 = t2 * t;
			const double off = d0 * (2.0 * t3 - 3.0 * t2 + 1.0) + g0 * run * (t3 - 2.0 * t2 + t) + d1 * (3.0 * t2 - 2.0 * t3) + g1 * run * (t3 - t2);
			r.y[i] += (float)off;
			r.drop_l[i] -= (float)off;
			r.drop_r[i] -= (float)off;
		}
	};
	if (ease.far_a > 0) {
		window(ease.pin_a, ease.far_a, ease.pin_a, ease.was_a);
	}
	if (ease.far_b > 0) {
		window(n - 1 - ease.far_b, n - 1 - ease.pin_b, m - 1 - ease.was_b, m - 1 - ease.pin_b);
	}
	for (int i = 0; i < n; i++) {
		if (i <= ease.pin_a || ease.far_a == 0 || i >= ease.far_a) {
			if (ease.far_a > 0 && i <= ease.pin_a) {
				take(i, i);
			} else if (ease.far_b == 0 || i <= n - 1 - ease.far_b) {
				take(i, i + shift);
			} else if (i >= n - 1 - ease.pin_b) {
				take(i, m - n + i);
			}
		}
	}
	for (int i = 0; i < n; i++) {
		int j = i;
		while (j < n && r.tunnel[j]) {
			j++;
		}
		std::vector<float> s((size_t)(j - i), 0.0f);
		for (int k = i + 1; k < j; k++) {
			s[k - i] = s[k - i - 1] + (float)std::hypot(r.x[k] - r.x[k - 1], r.z[k] - r.z[k - 1]);
		}
		for (int k = i; k < j; k++) {
			r.inside[k] = std::min(s[k - i], s.back() - s[k - i]);
		}
		i = j;
	}
}

// A roundabout beside a motorway stands on made ground. A deck running up to it would bring its walls into the
// ring, across the mouths of the other roads.
void WorldGen::clear_rings(Road &r, bool at_a, bool at_b) {
	const size_t n = r.x.size();
	for (int e = 0; e < 2; e++) {
		const NodeInfo &node = e == 0 ? r.a : r.b;
		for (size_t i = 0; i < n && (e == 0 ? at_a : at_b); i++) {
			const size_t k = e == 0 ? i : n - 1 - i;
			if (std::hypot(r.x[k] - node.x, r.z[k] - node.z) > node.core + 10.0) {
				break;
			}
			r.bridge[k] = 0;
		}
	}
}

// The road as it is built between its two places: the raw one, but for a corner nobody could drive round. Only
// for such a one the road is laid out once more. The places at its ends and on its way, planned with the raw
// road, keep it as it was as far as their streets and lots go.
std::shared_ptr<const WorldGen::Eased> WorldGen::eased_road(int64_t ci, int64_t cj, int dir) const {
	const uint64_t k = key(ci, cj);
	auto &cache = eased_cache[dir];
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = cache.find(k);
		if (it != cache.end()) {
			return it->second;
		}
	}
	auto made = std::make_shared<Eased>();
	made->road = raw_road(ci, cj, dir);
	if (made->road) {
		const Road &raw = *made->road;
		// How far from its middle a place needs the road as it was.
		auto reach = [&](const Settlement *s, int64_t wi, int64_t wj, bool starts) {
			double far = 0.0;
			for (size_t w = 0; s && w < s->ways.size(); w++) {
				if (s->ways[w].ci != wi || s->ways[w].cj != wj || s->ways[w].dir != dir || s->ways[w].starts != starts) {
					continue;
				}
				far = s->plan.pieces[w].empty() ? 30.0 : s->plan.pieces[w].back().s1 + 30.0;
				for (const auto *list : { &s->plan.lots, &s->plan.facilities }) {
					for (const town::Lot &l : *list) {
						if (l.arm == (int)w && l.piece < 0) {
							far = std::max(far, l.along + l.w * 0.5 + 3.0);
						}
					}
				}
			}
			return far;
		};
		Ease ease;
		const std::shared_ptr<const Settlements> here = settlements(ci, cj), there = settlements(ci + DI[dir], cj + DJ[dir]);
		ease.keep_a = reach((*here)[0].get(), ci, cj, true);
		ease.keep_b = reach((*there)[0].get(), ci, cj, false);
		if (const Settlement *hamlet = (*here)[(size_t)dir + 1].get()) {
			const double at = hamlet->ways[0].at;
			ease.stop_a = at - reach(hamlet, ci, cj, false);
			ease.stop_b = raw.length - at - reach(hamlet, ci, cj, true);
		}
		// Bridges over motorways, their ramps and the slip roads that join there were planned with the raw road.
		for (const Crossing &c : raw.crossings) {
			ease.stop_a = std::min(ease.stop_a, c.along - 360.0);
			ease.stop_b = std::min(ease.stop_b, raw.length - c.along - 360.0);
		}
		// A station lies where the raw road crosses the line, and square to it.
		std::vector<double> s(raw.x.size(), 0.0);
		for (size_t i = 1; i < s.size(); i++) {
			s[i] = s[i - 1] + std::hypot(raw.x[i] - raw.x[i - 1], raw.z[i] - raw.z[i - 1]);
		}
		std::vector<RailCross> rails;
		find_crosses(raw.x, raw.z, s, rails);
		for (const RailCross &c : rails) {
			if (c.gate) {
				ease.stop_a = std::min(ease.stop_a, c.at - 130.0);
				ease.stop_b = std::min(ease.stop_b, raw.length - c.at - 130.0);
			}
		}
		if (has_corner(raw, ease)) {
			std::unique_ptr<Road> r = generate_road(ci, cj, dir, raw.a, raw.b, raw.laid > 0, raw.laid > 1 ? plain_road(ci, cj, dir).get() : nullptr, &ease);
			if (ease.far_a > 0 || ease.far_b > 0) {
				keep_unmoved(*r, raw, ease);
				made->ease = ease;
				made->road = std::move(r);
			}
		}
	}
	std::unique_lock<QuickLock> lock(steps_mtx);
	return cache.emplace(k, made).first->second;
}

WorldGen::RawRoads WorldGen::raw_roads(int64_t ci, int64_t cj) const {
	RawRoads out;
	for (int dir = 0; dir < 4; dir++) {
		if (std::shared_ptr<const Road> r = raw_road(ci, cj, dir)) {
			out.push_back(r);
		}
	}
	return out;
}

// Whether a road could come this near to a place at all, known without laying it out.
bool WorldGen::raw_reaches(int64_t ci, int64_t cj, int dir, double x, double z, double room) const {
	NodeInfo a, b;
	if (!edge_exists(ci, cj, dir, a, b)) {
		return false;
	}
	const double far = ROAD_MARGIN + room;
	return x > std::min(a.x, b.x) - far && x < std::max(a.x, b.x) + far && z > std::min(a.z, b.z) - far && z < std::max(a.z, b.z) + far;
}

// ---------------------------------------------------------------------------
// Settlements
// ---------------------------------------------------------------------------

std::shared_ptr<const WorldGen::Settlement> WorldGen::plan_place(const NodeInfo &middle, int type, double radius, int slot, std::vector<Settlement::Way> ways) const {
	town::Input in;
	in.seed = hash_combine(seed, middle.ci, middle.cj, 700 + slot);
	in.x = middle.x;
	in.z = middle.z;
	in.y = middle.y;
	in.type = type;
	in.radius = radius;
	in.style = std::clamp((int)((0.5 + 0.9 * perlin(seed + 51, middle.x / 40000.0, middle.z / 40000.0)) * 6.0), 0, 5);
	in.height = [this](double x, double z) { return base_height(x, z); };
	in.wet = [this](double x, double z, double h) { return is_wet(x, z, h); };
	const double far = radius * 1.7 + 260.0;
	for (const Settlement::Way &w : ways) {
		const std::shared_ptr<const Road> raw = raw_road(w.ci, w.cj, w.dir);
		if (!raw) {
			return nullptr;
		}
		std::vector<double> s(raw->x.size(), 0.0);
		for (size_t i = 1; i < s.size(); i++) {
			s[i] = s[i - 1] + std::hypot(raw->x[i] - raw->x[i - 1], raw->z[i] - raw->z[i - 1]);
		}
		town::Arm a;
		a.cls = raw->cls;
		a.x.push_back(middle.x);
		a.z.push_back(middle.z);
		a.y.push_back(middle.y);
		a.s.push_back(0.0);
		for (size_t q = 0; q < s.size(); q++) {
			size_t i = w.starts ? q : s.size() - 1 - q;
			double out = w.starts ? s[i] - w.at : w.at - s[i];
			if (out < 2.0) {
				continue;
			}
			bool bridge = false; // of a motorway, whose ramps are not for building on
			for (const Crossing &c : raw->crossings) {
				bridge = bridge || std::fabs(s[i] - c.along) < 340.0;
			}
			if (out > far || raw->tunnel[i] || bridge) {
				break;
			}
			a.x.push_back(raw->x[i]);
			a.z.push_back(raw->z[i]);
			a.y.push_back(raw->y[i]);
			a.s.push_back(out);
		}
		if (a.x.size() < 12) {
			return nullptr;
		}
		in.arms.push_back(a);
	}
	auto made = std::make_shared<Settlement>();
	// Where two roads come in side by side it is a smaller place, that ends before they do.
	const double whole = in.radius;
	for (double share : { 1.0, 0.8, 0.62, 0.48 }) {
		in.radius = whole * share;
		made->plan = town::plan(in);
		if (!made->plan.nodes.empty()) {
			break;
		}
	}
	if (made->plan.nodes.empty()) {
		return nullptr;
	}
	made->middle = middle;
	made->middle.type = type;
	made->radius = in.radius;
	made->style = in.style;
	made->slot = slot;
	made->first_node = slot * PER_PLACE;
	made->first_street = slot == 0 ? ROADS_OPEN : slot * PER_PLACE;
	int number = made->first_street + (int)made->plan.streets.size();
	for (size_t i = 0; i < ways.size(); i++) {
		ways[i].first_piece = number;
		number += (int)made->plan.pieces[i].size();
	}
	made->ways = std::move(ways);
	return made;
}

std::shared_ptr<const WorldGen::Settlements> WorldGen::settlements(int64_t ci, int64_t cj) const {
	const uint64_t k = key(ci, cj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = place_cache.find(k);
		if (it != place_cache.end()) {
			return it->second;
		}
	}
	if (!places_made.claim(k)) {
		return settlements(ci, cj);
	}
	auto made = std::make_shared<Settlements>();
	NodeInfo n = place_at(ci, cj);
	seat_node(n);
	std::vector<std::array<int64_t, 3>> want; // its own roads, and for a settlement those that come in as well
	for (int dir = 0; dir < 4; dir++) {
		want.push_back({ ci, cj, dir });
		if (n.exists && n.type >= 1 && n.type <= 3) {
			want.push_back({ ci - DI[dir], cj - DJ[dir], dir });
		}
	}
	raw_ahead(want);
	if (n.exists && n.type >= 1 && n.type <= 3) {
		std::vector<Settlement::Way> ways;
		for (int dir = 0; dir < 4; dir++) {
			if (raw_road(ci, cj, dir)) {
				ways.push_back({ ci, cj, dir, true, 0.0, 0 });
			}
			const std::shared_ptr<const Road> in = raw_road(ci - DI[dir], cj - DJ[dir], dir);
			if (in) {
				ways.push_back({ ci - DI[dir], cj - DJ[dir], dir, false, in->length, 0 });
			}
		}
		if (!ways.empty()) {
			(*made)[0] = plan_place(n, n.type, place_radius(ci, cj, n), 0, ways);
		}
	}
	// Hamlets and roadside villages half way along the roads, most of all where the country is thickly settled.
	const RawRoads own = raw_roads(ci, cj);
	for (const auto &r : own) {
		double roll = hash01(seed, ci, cj, 720 + r->dir), pop = (r->a.pop + r->b.pop) * 0.5;
		if (roll > 0.1 + 0.75 * pop) {
			continue;
		}
		double ra = std::max(place_radius(r->a.ci, r->a.cj, r->a), 60.0), rb = std::max(place_radius(r->b.ci, r->b.cj, r->b), 60.0);
		double radius = 95.0 + 95.0 * hash01(seed, ci, cj, 730 + r->dir);
		double s0 = ra * 1.3 + 420.0 + radius, s1 = r->length - rb * 1.3 - 420.0 - radius;
		if (s1 < s0) {
			continue;
		}
		double at = lerp(s0, s1, hash01(seed, ci, cj, 740 + r->dir)), gone = 0.0;
		size_t mid = 0;
		for (size_t i = 1; i < r->x.size(); i++) {
			gone += std::hypot(r->x[i] - r->x[i - 1], r->z[i] - r->z[i - 1]);
			mid = i;
			if (gone >= at) {
				break;
			}
		}
		at = gone;
		bool good = mid > 60 && mid + 60 < r->x.size();
		double lo = 1e9, hi = -1e9;
		for (size_t i = good ? mid - 40 : 0; good && i <= mid + 40; i++) {
			good = !r->bridge[i] && !r->tunnel[i];
			if (i + 14 > mid && i < mid + 14) {
				lo = std::min(lo, (double)r->y[i]);
				hi = std::max(hi, (double)r->y[i]);
			}
			if (i % 10 == 0) {
				good = good && std::fabs(r->drop_l[i]) < 3.5 && std::fabs(r->drop_r[i]) < 3.5 && r->y[i] < 900.0f && r->y[i] > 3.0f;
			}
		}
		for (const Crossing &c : r->crossings) {
			good = good && std::fabs(c.along - at) > radius * 1.7 + 620.0;
		}
		if (!good || hi - lo > 6.0) {
			continue;
		}
		NodeInfo m;
		m.exists = true;
		m.ci = ci;
		m.cj = cj;
		m.x = r->x[mid];
		m.z = r->z[mid];
		m.y = r->y[mid];
		m.pop = pop;
		// Side streets need fairly level, dry ground round the middle too.
		for (int d = 0; d < 16 && good; d++) {
			const double off = d < 8 ? 45.0 : 90.0, hx = m.x + std::cos(d * 0.7853982) * off, hz = m.z + std::sin(d * 0.7853982) * off;
			const double h = base_height(hx, hz);
			good = std::fabs(h - m.y) < off * 0.15 && !too_wet(*land, hx, hz, h, 30.0);
		}
		if (!good) {
			continue;
		}
		const double room = radius * 1.3 + 120.0;
		good = rail_gap(m.x, m.z, room + 230.0) > room + 220.0;
		for (int64_t b = cj - 1; b <= cj + 1 && good; b++) {
			for (int64_t a = ci - 1; a <= ci + 1 && good; a++) {
				for (int dir = 0; dir < 4 && good; dir++) {
					if ((a == ci && b == cj && dir == r->dir) || !raw_reaches(a, b, dir, m.x, m.z, room)) {
						continue;
					}
					const std::shared_ptr<const Road> o = raw_road(a, b, dir);
					for (size_t i = 0; i < o->x.size() && good; i += 5) {
						good = std::hypot(o->x[i] - m.x, o->z[i] - m.z) > room;
					}
				}
			}
		}
		for (const auto &w : motorways_in(m.x - room - 120.0, m.z - room - 120.0, m.x + room + 120.0, m.z + room + 120.0, true)) {
			for (size_t i = 0; i < w->x.size() && good; i += 5) {
				good = std::hypot(w->x[i] - m.x, w->z[i] - m.z) > room + 100.0;
			}
		}
		if (!good) {
			continue;
		}
		int slot = r->dir + 1;
		(*made)[slot] = plan_place(m, 1, radius, slot, { { ci, cj, r->dir, false, at, 0 }, { ci, cj, r->dir, true, at, 0 } });
	}
	std::shared_ptr<const Settlements> kept;
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		kept = place_cache.emplace(k, made).first->second;
	}
	places_made.done(k);
	return kept;
}

bool WorldGen::has_hamlet(int64_t ci, int64_t cj, int dir) const {
	return (*settlements(ci, cj))[(size_t)dir + 1] != nullptr;
}

// ---------------------------------------------------------------------------
// Cells
// ---------------------------------------------------------------------------

// A junction of a settlement, without the list of its roads.
WorldGen::NodeInfo WorldGen::town_node(const Settlement &s, int i) {
	const town::Junction &j = s.plan.nodes[(size_t)i];
	NodeInfo n;
	n.exists = true;
	n.ci = s.middle.ci;
	n.cj = s.middle.cj;
	n.k = s.first_node + i;
	n.x = j.x;
	n.z = j.z;
	n.y = (float)j.y;
	n.gx = j.gx;
	n.gz = j.gz;
	n.type = i == 0 ? s.middle.type : 0;
	n.radius = (float)j.radius;
	n.ring = j.ring;
	n.control = j.control;
	n.district = j.district;
	n.dead_end = j.dead_end;
	double half = 2.5;
	for (const town::ArmRef &a : j.arms) {
		half = std::max(half, a.half);
	}
	n.core = j.dead_end ? j.radius : (j.control == town::ROUNDABOUT ? j.ring + 3.8 : half * 1.05);
	return n;
}

// A junction in open country.
WorldGen::NodeInfo WorldGen::lonely_node(int64_t ci, int64_t cj) const {
	NodeInfo n = place_at(ci, cj);
	if (!n.exists) {
		return n;
	}
	seat_node(n);
	static const double COMPASS[4] = { 0.0, 1.5707963267948966, 0.7853981633974483, -0.7853981633974483 };
	town::Junction j;
	int main = 0, best = 9, second = 9;
	double half = 0.0;
	for (int dir = 0; dir < 4; dir++) {
		for (int in = 0; in < 2; in++) {
			int64_t fi = in ? ci - DI[dir] : ci, fj = in ? cj - DJ[dir] : cj;
			NodeInfo a, b;
			if (!edge_exists(fi, fj, dir, a, b)) {
				continue;
			}
			n.arms.push_back({ fi, fj, in ? part_number(fi, fj, dir, 0, false) : dir, in == 0 });
			int cls = road_class(fi, fj, dir, a, b);
			town::ArmRef r;
			r.angle = COMPASS[dir] + n.turn + (in ? 3.14159265358979 : 0.0);
			r.angle -= 6.283185307179586 * std::floor(r.angle / 6.283185307179586);
			r.half = cls == 0 ? 4.2 : (cls == 1 ? 3.3 : 2.4);
			half = std::max(half, r.half);
			j.arms.push_back(r);
			main += cls == 0;
			if (cls < best) {
				second = best;
				best = cls;
			} else {
				second = std::min(second, cls);
			}
		}
	}
	std::sort(j.arms.begin(), j.arms.end(), [](const town::ArmRef &a, const town::ArmRef &b) { return a.angle < b.angle; });
	town::shape_junction(j, 9.0);
	n.radius = (float)j.radius;
	n.core = std::max(half * 1.1, 4.0);
	n.dead_end = j.arms.size() == 1;
	n.control = best < second && j.arms.size() >= 3 ? town::PRIORITY : town::GIVE_WAY;
	if (n.dead_end) {
		n.radius = 11.0f;
		n.core = 11.0;
	} else if (j.arms.size() >= 5 || (j.arms.size() >= 3 && main >= 2 && second == 0 && hash01(seed, ci, cj, 12) < 0.45)) {
		n.control = town::ROUNDABOUT;
		n.ring = 17.0;
		n.core = n.ring + 3.8;
		n.radius = 27.0f;
	}
	return n;
}

// A length of a raw road, sampled evenly afresh.
std::unique_ptr<WorldGen::Road> WorldGen::cut_road(const Road &raw, double s0, double s1) const {
	auto r = std::make_unique<Road>();
	r->cls = raw.cls;
	r->half_width = raw.half_width;
	r->lane_width = raw.lane_width;
	r->speed_limit = raw.speed_limit;
	r->a = raw.a;
	r->b = raw.b;
	const size_t m = raw.x.size();
	std::vector<double> s(m, 0.0);
	for (size_t i = 1; i < m; i++) {
		s[i] = s[i - 1] + std::hypot(raw.x[i] - raw.x[i - 1], raw.z[i] - raw.z[i - 1]);
	}
	s0 = std::max(s0, 0.0);
	s1 = std::min(s1, s.back());
	const size_t n = (size_t)std::max(4L, std::lround((s1 - s0) / ROAD_STEP)) + 1;
	r->x.resize(n);
	r->z.resize(n);
	r->y.resize(n);
	r->bank.resize(n);
	r->drop_l.resize(n);
	r->drop_r.resize(n);
	r->bridge.assign(n, 0);
	r->built.assign(n, 0);
	r->extra.assign(n, 0.0f);
	r->tunnel.assign(n, 0);
	r->inside.assign(n, 0.0f);
	size_t seg = 0;
	for (size_t i = 0; i < n; i++) {
		double at = lerp(s0, s1, (double)i / (double)(n - 1));
		while (seg + 2 < m && s[seg + 1] < at) {
			seg++;
		}
		double t = clamp01((at - s[seg]) / std::max(s[seg + 1] - s[seg], 1e-6));
		CurvePoint c = road_curve(raw, (double)seg + t);
		r->x[i] = c.x;
		r->z[i] = c.z;
		r->y[i] = (float)c.y;
		r->bank[i] = (float)c.bank;
		r->drop_l[i] = (float)lerp((double)raw.drop_l[seg], (double)raw.drop_l[seg + 1], t);
		r->drop_r[i] = (float)lerp((double)raw.drop_r[seg], (double)raw.drop_r[seg + 1], t);
		size_t near = t < 0.5 ? seg : seg + 1;
		r->bridge[i] = raw.bridge[near];
		r->tunnel[i] = raw.tunnel[near];
		r->inside[i] = (float)lerp((double)raw.inside[seg], (double)raw.inside[seg + 1], t);
		if (i > 0) {
			r->length += std::hypot(r->x[i] - r->x[i - 1], r->z[i] - r->z[i - 1]);
		}
	}
	return r;
}

// Brings both ends of a road onto the surfaces of its junctions.
void WorldGen::settle_ends(Road &r, double most) {
	const size_t n = r.x.size();
	double ra = std::min(r.a.radius + 2.0, r.length * 0.35), rb = std::min(r.b.radius + 2.0, r.length * 0.35);
	// A roundabout is level out to its rim, however short the road is that leaves it.
	const double left = (r.length - rb) * 0.68, right = (r.length - ra) * 0.68;
	if (r.a.ring > 0.0) {
		ra = std::max(ra, std::min(r.a.radius + 2.0, left));
	}
	if (r.b.ring > 0.0) {
		rb = std::max(rb, std::min(r.b.radius + 2.0, right));
	}
	std::vector<double> at(n, 0.0), y(n), t;
	for (size_t i = 1; i < n; i++) {
		at[i] = at[i - 1] + std::hypot(r.x[i] - r.x[i - 1], r.z[i] - r.z[i - 1]);
	}
	size_t ia = 0, ib = n - 1; // the last sample on each junction
	while (ia + 1 < n && at[ia + 1] <= ra) {
		ia++;
	}
	while (ib > ia + 1 && r.length - at[ib - 1] <= rb) {
		ib--;
	}
	const double ya = r.a.level(r.x[ia], r.z[ia]), yb = r.b.level(r.x[ib], r.z[ib]);
	const double gentle = r.in_town || r.cls == 0 ? 0.07 : (r.cls == 1 ? 0.095 : 0.13);
	const double steepest = std::max(gentle, std::fabs(yb - ya) / std::max(at[ib] - at[ia], 1.0) * (r.in_town ? 1.12 : 1.35));
	// In open country a road leaves the level of a junction gradually, as a wheel at speed needs it.
	const double bow = r.in_town ? 0.0 : std::min(steepest / 0.0019, (at[ib] - at[ia]) * 0.2);
	const double soft = most * 2.5; // how far from an end the profile may be changed
	std::vector<double> spare(n, 0.0); // a bridge and its ramps may stand above an even climb
	for (size_t i = 0; i < n; i++) {
		if (r.bridge[i]) {
			for (size_t k = 0; k < n; k++) {
				spare[k] = std::max(spare[k], 5.0 * (1.0 - smoothstep(40.0, 130.0, std::fabs(at[k] - at[i]))) * smoothstep(20.0, 80.0, std::min(at[k] - ra, r.length - rb - at[k])));
			}
		}
	}
	for (size_t i = 0; i < n; i++) {
		if (i <= ia) {
			y[i] = r.a.level(r.x[i], r.z[i]);
		} else if (i >= ib) {
			y[i] = r.b.level(r.x[i], r.z[i]);
		} else {
			// Further away the road keeps its own shape, so the limit opens out.
			auto climb = [&](double d) { return (d < bow ? 0.5 * steepest * d * d / bow : steepest * (d - 0.5 * bow)) + (r.in_town ? 0.004 : 0.0006) * std::max(0.0, d - soft * 0.4) * std::max(0.0, d - soft * 0.4); };
			double da = climb(at[i] - at[ia]), db = climb(at[ib] - at[i]);
			y[i] = std::clamp((double)r.y[i], std::max(ya - da, yb - db), std::min(ya + da, yb + db) + spare[i]);
		}
	}
	std::vector<uint8_t> eased(n, 0);
	for (size_t i = 0; i < n; i++) {
		if (at[i] < ra + soft || r.length - at[i] < rb + soft) {
			eased[i] = 1;
		} else if (std::fabs(y[i] - r.y[i]) > 0.001) {
			for (size_t k = i > 14 ? i - 14 : 0; k <= std::min(i + 14, n - 1); k++) {
				eased[k] = 1; // where a limit took hold there is a corner
			}
		}
	}
	for (int pass = 0; pass < 14; pass++) {
		t = y;
		for (size_t i = ia + 1; i < ib; i++) {
			if (eased[i]) {
				y[i] = t[i] * 0.5 + (t[i - 1] + t[i + 1]) * 0.25;
			}
		}
	}
	// It leaves the even plane of each junction gradually: held to it and then let go, the profile
	// would have a corner there which a wheel feels.
	town::ease_profile(y, at, ia, ib);
	// Whatever still bends more sharply than a wheel at speed should feel is drawn out longer.
	// Each pass evens out the bending itself, so the slope at either end of the stretch stays.
	const double curve = (r.cls == 2 ? 0.0032 : 0.0021) * ROAD_STEP * ROAD_STEP;
	for (int pass = 0; !r.in_town && pass < 1600; pass++) {
		if (pass % 16 == 0) {
			std::fill(eased.begin(), eased.end(), 0);
			bool any = false;
			for (size_t i = ia + 1; i < ib; i++) {
				if (std::fabs(y[i - 1] - 2.0 * y[i] + y[i + 1]) > curve) {
					std::fill(eased.begin() + (int64_t)(i > 12 ? i - 12 : 0), eased.begin() + (int64_t)std::min(i + 13, n), 1);
					any = true;
				}
			}
			if (!any) {
				break;
			}
		}
		t = y;
		for (size_t i = std::max(ia + 1, (size_t)2); i < ib && i + 2 < n; i++) {
			if (eased[i]) {
				y[i] -= 0.06 * (t[i - 2] - 4.0 * t[i - 1] + 6.0 * t[i] - 4.0 * t[i + 1] + t[i + 2]);
			}
		}
	}
	for (size_t i = 0; i < n; i++) {
		// Across: from the lie of one junction to that of the other, and its own banking far from both.
		const double over = smoothstep(ra, std::max(r.length - rb, ra + 1.0), at[i]), own = smoothstep(0.0, r.in_town ? 70.0 : most, std::min(at[i] - ra, r.length - rb - at[i]));
		size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : i;
		double dx = r.x[i1] - r.x[i0], dz = r.z[i1] - r.z[i0], l = std::hypot(dx, dz) + 1e-9;
		double rx = -dz / l, rz = dx / l;
		if (!r.tunnel[i]) { // the land beside it lies higher or lower than it did
			r.drop_l[i] += (float)(r.y[i] - y[i]);
			r.drop_r[i] += (float)(r.y[i] - y[i]);
		}
		r.y[i] = (float)y[i];
		r.bank[i] = (float)lerp(lerp(r.a.gx * rx + r.a.gz * rz, r.b.gx * rx + r.b.gz * rz, over), r.in_town ? 0.0 : (double)r.bank[i], own);
	}
}

// Near its ends a road was laid out before anybody knew where the settlement would stop. Where it
// stands high above the land there it goes on as a viaduct, and deep under it as a tunnel.
// keep: stretches from, to in metres along the road which are left as they are.
void WorldGen::leave_land(Road &r, const std::vector<std::array<double, 2>> &keep) const {
	const size_t n = r.x.size();
	std::vector<double> at(n, 0.0), off(n, 0.0), cover(n, 0.0);
	for (size_t i = 1; i < n; i++) {
		at[i] = at[i - 1] + std::hypot(r.x[i] - r.x[i - 1], r.z[i] - r.z[i - 1]);
	}
	for (size_t i = 1; i + 1 < n; i++) {
		const double end = std::min(at[i] - r.a.radius, r.length - at[i] - r.b.radius);
		if (end < 42.0 || end > 560.0 || std::any_of(keep.begin(), keep.end(), [&](const std::array<double, 2> &k) { return at[i] > k[0] && at[i] < k[1]; })) {
			continue;
		}
		off[i] = r.y[i] - base_height(r.x[i], r.z[i]);
		cover[i] = -off[i];
		if (cover[i] > TUNNEL_ROOF + 0.6) {
			const double dx = r.x[i + 1] - r.x[i - 1], dz = r.z[i + 1] - r.z[i - 1], l = std::hypot(dx, dz) + 1e-9;
			for (double side : { -7.0, 7.0 }) {
				cover[i] = std::min(cover[i], base_height(r.x[i] - dz / l * side, r.z[i] + dx / l * side) - r.y[i]);
			}
		}
	}
	// The length of a stretch off the land, with the part of it further along than was looked at.
	auto whole = [&](size_t i, size_t j, double sign, double least) {
		auto on = [&](size_t k) { return sign * (r.y[k] - base_height(r.x[k], r.z[k])) > least; };
		double length = (double)(j - i) * ROAD_STEP;
		for (size_t k = i; k-- > 0 && length < 640.0 && on(k);) {
			length += ROAD_STEP;
		}
		for (size_t k = j; k < n && length < 640.0 && on(k); k++) {
			length += ROAD_STEP;
		}
		return length;
	};
	for (size_t i = 0; i < n; i++) {
		size_t j = i;
		double top = 0.0;
		for (; j < n && !r.tunnel[j] && (r.bridge[j] || off[j] > 6.0); j++) {
			top = std::max(top, off[j]);
		}
		if (j - i >= 6 && worth_building(r.cls, true, top, whole(i, j, 1.0, 6.0))) {
			std::fill(r.bridge.begin() + (int64_t)i, r.bridge.begin() + (int64_t)j, 1);
		}
		i = std::max(i, j);
	}
	for (size_t i = 0; i < n; i++) {
		size_t j = i, fresh = 0;
		double top = 0.0;
		bool any = false;
		for (; j < n && !r.bridge[j] && (r.tunnel[j] || cover[j] > TUNNEL_ROOF + 0.6); j++) {
			top = std::max(top, cover[j]);
			any = any || r.tunnel[j];
			fresh += r.tunnel[j] ? 0 : 1;
		}
		if (fresh > 0 && j - i >= 12 && (any || worth_building(r.cls, false, top, whole(i, j, -1.0, TUNNEL_ROOF + 1.0)))) {
			for (size_t k = i; k < j; k++) {
				r.tunnel[k] = 1;
				r.inside[k] = (float)std::min(at[k] - at[i], at[j - 1] - at[k]);
				r.drop_l[k] = r.drop_r[k] = 0.0f;
			}
		}
		i = std::max(i, j);
	}
}

// How far from one of its ends an open road is still lined by the houses of the place it comes out of.
double WorldGen::houses_along(const Road &r, const Settlement *s, bool start) {
	if (!s) {
		return 0.0;
	}
	const size_t n = r.x.size();
	const double step = r.length / (double)(n - 1), most = std::min(r.length, 700.0);
	const size_t reach = std::min(n - 1, (size_t)(most / step));
	const size_t e = start ? 0 : n - 1;
	std::vector<double> at;
	for (const town::Lot &l : s->plan.lots) {
		if (std::hypot(l.x - r.x[e], l.z - r.z[e]) > most + 60.0) {
			continue;
		}
		double least = 1e18;
		size_t where = 0;
		for (size_t i = 0; i <= reach; i += 2) {
			const size_t k = start ? i : n - 1 - i;
			const double dx = l.x - r.x[k], dz = l.z - r.z[k], far = dx * dx + dz * dz;
			if (far < least) {
				least = far;
				where = i;
			}
		}
		if (std::sqrt(least) < r.half_width + l.d * 0.5 + 16.0) {
			at.push_back((double)where * step + l.w * 0.5);
		}
	}
	std::sort(at.begin(), at.end());
	double to = std::max(40.0, mouth_at(r, start) + 22.0);
	for (double a : at) {
		if (a > to + 110.0) {
			break;
		}
		to = std::max(to, a + 14.0);
	}
	return std::min(to, r.length);
}

void WorldGen::make_cell(int64_t ci, int64_t cj, Cell &out) const {
	out.places = settlements(ci, cj);
	auto dress = [](Road &r, const town::Section &sec, int type) {
		r.lanes = sec.lanes;
		r.lane_width = sec.lane;
		r.median = sec.median;
		r.park = sec.park;
		r.pave = sec.pave;
		r.half_width = sec.half();
		r.speed_limit = (float)std::min(sec.limit, 50.0); // as the sign at the edge says
		r.in_town = true;
		std::fill(r.built.begin(), r.built.end(), (uint8_t)type);
	};
	if (!(*out.places)[0]) {
		NodeInfo n = lonely_node(ci, cj);
		if (n.exists) {
			out.nodes.push_back(std::make_unique<NodeInfo>(std::move(n)));
		}
	}
	for (const auto &sp : *out.places) {
		if (!sp) {
			continue;
		}
		const Settlement &s = *sp;
		for (size_t i = 0; i < s.plan.nodes.size(); i++) {
			NodeInfo n = town_node(s, (int)i);
			for (const town::ArmRef &a : s.plan.nodes[i].arms) {
				if (a.arm < 0) {
					n.arms.push_back({ ci, cj, s.first_street + a.street, a.starts });
					continue;
				}
				const Settlement::Way &w = s.ways[(size_t)a.arm];
				if (a.piece >= 0) {
					n.arms.push_back({ ci, cj, w.first_piece + a.piece, a.starts == w.starts });
				} else {
					n.arms.push_back({ w.ci, w.cj, part_number(w.ci, w.cj, w.dir, s.slot > 0 ? 1 : 0, w.starts), w.starts });
				}
			}
			out.nodes.push_back(std::make_unique<NodeInfo>(std::move(n)));
		}
		for (size_t i = 0; i < s.plan.streets.size(); i++) {
			const town::Street &p = s.plan.streets[i];
			auto r = std::make_unique<Road>();
			const size_t n = p.x.size();
			r->ci = ci;
			r->cj = cj;
			r->dir = s.first_street + (int)i;
			r->kind = 1;
			r->cls = 1;
			r->x = p.x;
			r->z = p.z;
			r->y = p.y;
			r->bank = p.bank;
			r->drop_l.assign(n, 0.0f);
			r->drop_r.assign(n, 0.0f);
			r->bridge.assign(n, 0);
			r->built.assign(n, 0);
			r->extra.assign(n, 0.0f);
			r->tunnel.assign(n, 0);
			r->inside.assign(n, 0.0f);
			for (size_t q = 1; q < n; q++) {
				r->length += std::hypot(p.x[q] - p.x[q - 1], p.z[q] - p.z[q - 1]);
			}
			r->a = town_node(s, p.a);
			r->b = town_node(s, p.b);
			dress(*r, p.sec, s.middle.type);
			r->rank = p.rank;
			r->district = p.district;
			r->name = p.name;
			out.roads.push_back(std::move(r));
		}
		for (size_t k = 0; k < s.ways.size(); k++) {
			const Settlement::Way &w = s.ways[k];
			const std::shared_ptr<const Road> raw = raw_road(w.ci, w.cj, w.dir);
			for (size_t i = 0; i < s.plan.pieces[k].size(); i++) {
				const town::Piece &p = s.plan.pieces[k][i];
				auto r = w.starts ? cut_road(*raw, w.at + p.s0, w.at + p.s1) : cut_road(*raw, w.at - p.s1, w.at - p.s0);
				r->ci = ci;
				r->cj = cj;
				r->dir = w.first_piece + (int)i;
				r->a = town_node(s, w.starts ? p.a : p.b);
				r->b = town_node(s, w.starts ? p.b : p.a);
				r->cls = raw->cls == 0 ? 0 : 1;
				dress(*r, p.sec, s.middle.type);
				r->district = p.district;
				r->name = 100000 + (int)k;
				r->to_ci = w.starts ? w.ci + DI[w.dir] : w.ci;
				r->to_cj = w.starts ? w.cj + DJ[w.dir] : w.cj;
				settle_ends(*r, 34.0);
				cross_rails(*r);
				out.roads.push_back(std::move(r));
			}
		}
	}
	settle_lots(out);
	// The open roads, from the edge of one settlement to the edge of the next.
	const RawRoads own = raw_roads(ci, cj);
	for (const auto &raw : own) {
		const int dir = raw->dir;
		auto edge = [&](const Settlement *s, int64_t ni, int64_t nj, bool starts, NodeInfo &node) {
			double at = starts ? 0.0 : raw->length;
			if (!s) {
				node = lonely_node(ni, nj);
				node.arms.clear();
				return at;
			}
			for (size_t k = 0; k < s->ways.size(); k++) {
				const Settlement::Way &w = s->ways[k];
				if (w.ci == ci && w.cj == cj && w.dir == dir && w.starts == starts) {
					const auto &p = s->plan.pieces[k];
					node = town_node(*s, p.empty() ? 0 : p.back().b);
					double cut = p.empty() ? 0.0 : p.back().s1;
					return starts ? w.at + cut : w.at - cut;
				}
			}
			return at;
		};
		const int64_t bi = ci + DI[dir], bj = cj + DJ[dir];
		std::shared_ptr<const Settlements> there = settlements(bi, bj);
		const Settlement *hamlet = (*out.places)[(size_t)dir + 1].get();
		const std::shared_ptr<const Eased> eased = eased_road(ci, cj, dir);
		const std::vector<Part> parts = raw_parts(ci, cj, dir);
		for (size_t p = 0; p < parts.size(); p++) {
			const Part &q = parts[p];
			NodeInfo a = q.a, b = q.b;
			double s0 = q.s0, s1 = q.s1;
			if (q.first < 2) {
				s0 = q.first == 1 ? edge(hamlet, ci, cj, true, a) : edge((*out.places)[0].get(), ci, cj, true, a);
			}
			if (q.last < 2) {
				s1 = q.last == 1 ? edge(hamlet, ci, cj, false, b) : edge((*there)[0].get(), bi, bj, false, b);
			}
			auto r = cut_road(*eased->road, eased->ease.along(s0), eased->ease.along(s1));
			r->ci = ci;
			r->cj = cj;
			r->dir = dir + 4 * (int)p;
			r->a = a;
			r->b = b;
			settle_ends(*r, 60.0);
			r->tightest = tightest_bend(*r);
			// Where it crosses a motorway its height is settled already.
			std::vector<std::array<double, 2>> keep;
			for (const Crossing &c : raw->crossings) {
				const double at = eased->ease.along(c.along) - eased->ease.along(s0);
				keep.push_back({ at - 340.0, at + 340.0 });
			}
			leave_land(*r, keep);
			clear_rings(*r, q.first > 1, q.last > 1);
			cross_rails(*r, keep);
			lay_station(*r);
			r->town_a = q.first < 2 ? houses_along(*r, q.first == 1 ? hamlet : (*out.places)[0].get(), true) : 0.0;
			r->town_b = q.last < 2 ? houses_along(*r, q.last == 1 ? hamlet : (*there)[0].get(), false) : 0.0;
			if (r->length < r->town_a + r->town_b + 90.0) {
				r->town_a = r->town_a + r->town_b > 0.0 ? r->length : 0.0; // no use in letting everyone go for so short a way
			}
			if (q.first != 2 || q.last != 3) {
				add_farms(*r);
				place_site(*r);
				place_spots(*r);
			} else {
				r->speed_limit = std::min(r->speed_limit, 60.0f);
			}
			out.roads.push_back(std::move(r));
		}
	}
	add_motorways(ci, cj, out);
	cut_rails(ci, cj, out);
}

void WorldGen::ensure_cell_locked_free(int64_t ci, int64_t cj) {
	const uint64_t k = key(ci, cj);
	{
		std::shared_lock<QuickLock> lock(mtx);
		if (cells.find(k) != cells.end()) {
			return;
		}
	}
	Cell made;
	auto t0 = std::chrono::steady_clock::now(); // TEMPORARY
	make_cell(ci, cj, made);
	if (getenv("RAIL_WHY")) fprintf(stderr, "MADE %d %d %.1f\n", (int)ci, (int)cj, std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count()); // TEMPORARY
	std::unique_lock<QuickLock> lock(mtx);
	if (cells.find(k) != cells.end()) {
		return;
	}
	index_cell(cells[k] = std::move(made));
}

// Lots that are covered from side to side, so that any ground rising into them would stand up through the paving.
static bool paved_over(const town::Lot &l) {
	switch (l.use) {
		case town::HOUSE:
		case town::CHURCH:
		case town::BARN:
		case town::BUS_STOP:
		case town::TAXI_RANK:
		case town::GARDEN:
		case town::WOOD:
			return false;
		case town::TERRACE:
			return l.district == town::TOWN_CENTRE || l.district == town::CITY_CENTRE || l.district == town::OLD;
		default:
			return true;
	}
}
static constexpr double MOWN_OUT = 7.0, MOWN_IN = 9.0; // the grass before a house or a barn is kept short, from its door to the road
static constexpr double PAVED_BANK = 6.0; // the widest bank between a paved lot and the ground round it

// The ground under a paved lot follows the paving, which runs level from the back and up or down to the pavement before
// it: the same curve as Site::lie in kit_parts.cpp. Not where a road claims the ground (road_owns).
void WorldGen::lot_ground(double x, double z, double widen, bool road_owns, RoadHit &hit) const {
	if (!hit.lot || road_owns || !paved_over(*hit.lot)) {
		return;
	}
	const town::Lot &l = *hit.lot;
	const double dx = x - l.x, dz = z - l.z, fx = std::sin(l.yaw), fz = std::cos(l.yaw);
	const double t = clamp01((dx * fz - dz * fx) / l.w + 0.5), back = l.d * 0.5 - (dx * fx + dz * fz);
	const double front = t < 0.5 ? lerp(l.front_l, l.front_m, t * 2.0) : lerp(l.front_m, l.front_r, t * 2.0 - 1.0);
	const double g = clamp01((back - 0.4) / std::clamp(std::fabs(front) * 2.2, 3.0, 11.0));
	hit.weight = 1.0;
	hit.target = l.y + front * (1.0 - g * g * (3.0 - 2.0 * g)) - 0.1 - widen * 0.04;
}

// ---------------------------------------------------------------------------
// Finding things by place
// ---------------------------------------------------------------------------

// Calls each(index, bucket, entry) for everything a cell owns and every bucket it reaches, where index is one
// of the spatial indexes. Used the same way to add a cell and to take it out again.
template <typename Each>
void WorldGen::each_entry(const Cell &made, Each &&each) {
	auto over = [](double x0, double x1, double z0, double z1, double size, auto &&at) {
		for (int64_t bz = ifloor(z0 / size); bz <= ifloor(z1 / size); bz++) {
			for (int64_t bx = ifloor(x0 / size); bx <= ifloor(x1 / size); bx++) {
				at(key(bx, bz));
			}
		}
	};
	auto index_road = [&](const std::unique_ptr<Road> &r) {
		const Road *rp = r.get();
		// The ground of a settlement is shaped as a whole, so its streets reach less far.
		double reach = rp->in_town ? rp->wide() + 13.5 + 20.0 : rp->firm() + 1.5 + 64.0 + 40.0 + 26.0;
		for (size_t i = 0; i + 1 < rp->x.size(); i++) {
			over(std::min(rp->x[i], rp->x[i + 1]) - reach, std::max(rp->x[i], rp->x[i + 1]) + reach,
					std::min(rp->z[i], rp->z[i + 1]) - reach, std::max(rp->z[i], rp->z[i + 1]) + reach, BUCKET,
					[&](uint64_t k) { each(buckets, k, SegRef{ rp, (int)i }); });
		}
	};
	std::for_each(made.roads.begin(), made.roads.end(), index_road);
	std::for_each(made.rails.begin(), made.rails.end(), index_road);
	for (const auto &n : made.nodes) {
		double reach = n->core + 1.0 + ((n->k == 0 && n->type == 0) || n->outside ? 64.0 : 14.0) + 40.0;
		over(n->x - reach, n->x + reach, n->z - reach, n->z + reach, BUCKET, [&](uint64_t k) { each(node_buckets, k, (const NodeInfo *)n.get()); });
	}
	std::vector<const Settlement *> all;
	for (const auto &sp : *made.places) {
		all.push_back(sp.get());
	}
	for (const auto &sp : made.services) {
		all.push_back(sp.get());
	}
	for (size_t i = 0; i < all.size(); i++) {
		const Settlement *sp = all[i];
		const bool settled = i < made.places->size(); // services have no lots that settle_lots would move
		if (!sp) {
			continue;
		}
		const town::Ground &g = sp->plan.ground;
		over(g.x0, g.x0 + g.w * g.step, g.z0, g.z0 + g.h * g.step, PLACE_BUCKET, [&](uint64_t k) { each(place_buckets, k, sp); });
		for (const auto *list : { settled ? &made.lots[i] : &sp->plan.lots, settled ? &made.facilities[i] : &sp->plan.facilities }) {
			for (const town::Lot &l : *list) {
				if (l.use == town::BUS_STOP || l.use == town::TAXI_RANK) {
					continue;
				}
				double reach = std::hypot(l.w, l.d) * 0.5 + (paved_over(l) ? PAVED_BANK : l.use == town::HOUSE || l.use == town::BARN ? MOWN_OUT : 0.0);
				over(l.x - reach, l.x + reach, l.z - reach, l.z + reach, BUCKET, [&](uint64_t k) { each(lot_buckets, k, &l); });
			}
		}
	}
}

// Adds what a cell owns to the spatial indexes. Caller holds the write lock.
void WorldGen::index_cell(const Cell &made) {
	each_entry(made, [](auto &index, uint64_t k, auto entry) { index[k].push_back(entry); });
}

// Takes what a cell owns out of the spatial indexes, letting go of the write lock now and then: a city has
// tens of thousands of entries. The cell must stay in memory until this is done.
void WorldGen::unindex_cell(const Cell &made, std::unique_lock<QuickLock> &lock) {
	int done = 0;
	auto breathe = [&]() {
		if (++done % 256 == 0) {
			lock.unlock();
			std::this_thread::yield();
			lock.lock();
		}
	};
	each_entry(made, [&](auto &index, uint64_t k, auto entry) {
		breathe();
		auto it = index.find(k);
		if (it == index.end()) {
			return;
		}
		auto &list = it->second;
		list.erase(std::remove(list.begin(), list.end(), entry), list.end());
		if (list.empty()) {
			index.erase(it);
		}
	});
	auto forget_site = [&](const Site &s) {
		each_site_bucket(s, [&](uint64_t k) {
			breathe();
			auto it = site_buckets.find(k);
			if (it == site_buckets.end()) {
				return;
			}
			auto &list = it->second;
			list.erase(std::remove(list.begin(), list.end(), &s), list.end());
			if (list.empty()) {
				site_buckets.erase(it);
			}
		});
	};
	for (const auto &r : made.roads) {
		if (r->site.kind != 0) {
			forget_site(r->site);
		}
		for (const Site &p : r->spots) {
			forget_site(p);
		}
		if (r->station.kind != 0) {
			forget_site(r->station);
		}
	}
}

// Forgets cells far from a point, so a very long drive does not keep every road
// it has ever passed in memory. One cell at a time, and the memory is given back without
// the lock, because the wheels feel for the ground all the while and must never wait.
int64_t WorldGen::evict_far(double x, double z, double radius) {
	land->evict_far(x, z, radius);
	auto far_keys = [&](const auto &map) {
		std::vector<uint64_t> out;
		for (const auto &kv : map) {
			int64_t ci = (int32_t)(uint32_t)(kv.first >> 32), cj = (int32_t)(uint32_t)(kv.first & 0xffffffffu);
			double cx = ((double)ci + 0.5) * CELL - x, cz = ((double)cj + 0.5) * CELL - z;
			if (cx * cx + cz * cz > radius * radius) {
				out.push_back(kv.first);
			}
		}
		return out;
	};
	auto prune = [&](auto &map) {
		std::vector<typename std::decay_t<decltype(map)>::node_type> gone; // let go of after the lock
		std::unique_lock<QuickLock> lock(steps_mtx);
		for (uint64_t k : far_keys(map)) {
			gone.push_back(map.extract(k));
		}
		lock.unlock();
	};
	prune(node_cache);
	for (auto &one : raw_cache) {
		prune(one);
	}
	for (auto &one : plain_cache) {
		prune(one);
	}
	for (auto &one : eased_cache) {
		prune(one);
	}
	for (auto &one : built_cache) {
		prune(one);
	}
	prune(place_cache);
	{
		// These are few, or small, and soon made again.
		std::unique_lock<QuickLock> lock(steps_mtx);
		if (hub_cache.size() > 600) {
			hub_cache.clear();
			first_hubs.clear();
		}
		if (std::max(motorway_cache.size(), laid_cache.size()) > 90) {
			motorway_cache.clear();
			laid_cache.clear();
			motorway_plans.clear();
		}
		if (route_cache.size() > 900) {
			route_cache.clear();
		}
	}
	{
		// Railways, by where they lie. Where there are any, and where they stop, is so little that it stays.
		std::vector<std::shared_ptr<const RailLine>> gone;
		std::unique_lock<QuickLock> lock(steps_mtx);
		for (auto *all : { &rail_cache, &course_cache }) {
			for (auto it = all->begin(); it != all->end();) {
				if (!it->second) {
					++it;
					continue;
				}
				const RailLine &r = *it->second;
				if (std::hypot((r.minx + r.maxx) * 0.5 - x, (r.minz + r.maxz) * 0.5 - z) > radius + 12000.0) {
					gone.push_back(it->second);
					it = all->erase(it);
				} else {
					++it;
				}
			}
		}
		lock.unlock();
	}
	std::vector<uint64_t> keys;
	{
		std::shared_lock<QuickLock> lock(mtx);
		keys = far_keys(cells);
	}
	int64_t count = 0;
	for (uint64_t k : keys) {
		decltype(cells)::node_type gone;
		{
			std::unique_lock<QuickLock> lock(mtx);
			auto it = cells.find(k);
			if (it == cells.end()) {
				continue;
			}
			// Out of the list first, so that whoever asks for this cell meanwhile makes it afresh.
			settled.erase(k);
			gone = cells.extract(it);
			unindex_cell(gone.mapped(), lock);
		}
		count++;
		std::this_thread::yield(); // whoever waits for the ground goes first
	}
	return count;
}

const WorldGen::Road *WorldGen::find_road(int64_t ci, int64_t cj, int64_t dir) const {
	auto it = cells.find(key(ci, cj));
	if (it == cells.end()) {
		return nullptr;
	}
	for (const auto &r : it->second.roads) {
		if (r->dir == dir) {
			return r.get();
		}
	}
	return nullptr;
}

const WorldGen::NodeInfo *WorldGen::find_node(int64_t ci, int64_t cj, int64_t k) const {
	auto it = cells.find(key(ci, cj));
	if (it == cells.end()) {
		return nullptr;
	}
	for (const auto &n : it->second.nodes) {
		if (n->k == k) {
			return n.get();
		}
	}
	return nullptr;
}

// The ground as settlements have shaped it, before roads: land is the natural height on
// the way in. Caller holds a lock.
void WorldGen::place_query(double x, double z, double base, double widen, RoadHit &hit, double &land) const {
	auto it = place_buckets.find(key(ifloor(x / PLACE_BUCKET), ifloor(z / PLACE_BUCKET)));
	if (it == place_buckets.end()) {
		return;
	}
	for (const Settlement *s : it->second) {
		double y = 0.0, share = 0.0;
		if (s->plan.ground.at(x, z, y, share) && (share *= dry_weight(*this->land, x, z, 4.0)) > hit.share) {
			hit.share = share;
			hit.place = s;
			land = lerp(base, y - widen * 0.04, share);
		}
	}
	if (!hit.place) {
		return;
	}
	auto lit = lot_buckets.find(key(ifloor(x / BUCKET), ifloor(z / BUCKET)));
	if (lit == lot_buckets.end()) {
		return;
	}
	double keep = 1.0, sum = 0.0, all = 0.0;
	for (const town::Lot *l : lit->second) {
		double dx = x - l->x, dz = z - l->z, fx = std::sin(l->yaw), fz = std::cos(l->yaw);
		const double beside = l->w * 0.5 - std::fabs(dx * -fz + dz * fx), before = dx * fx + dz * fz - l->d * 0.5;
		double inside = std::min(beside, l->d * 0.5 - std::fabs(dx * fx + dz * fz));
		if ((l->use == town::HOUSE || l->use == town::BARN) && beside > 0.0 && before > -MOWN_IN && before < MOWN_OUT) {
			hit.mown = true; // or its blades would stand in the drive
		}
		if (inside > 0.0) {
			if (!hit.lot) {
				hit.lot = l;
			}
		} else if (inside > -PAVED_BANK && paved_over(*l)) {
			// A paved lot is level to its very edge, and the ground round it takes up the difference.
			const double level = l->y - widen * 0.04;
			const double w = hit.share * (1.0 - smoothstep(0.0, std::clamp(std::fabs(level - land) * 1.8, 1.0, PAVED_BANK), -inside));
			if (w > 0.0) {
				keep *= 1.0 - w;
				sum += level * w * w / (1.001 - w);
				all += w * w / (1.001 - w);
			}
		}
	}
	{
		const town::Lot *l = hit.lot;
		if (l && paved_over(*l)) {
			land = l->y - widen * 0.04;
			return;
		}
		if (all > 0.0) {
			land = lerp(sum / all, land, keep);
		}
		if (l) {
			const double dx = x - l->x, dz = z - l->z, fx = std::sin(l->yaw), fz = std::cos(l->yaw);
			const double inside = std::min(l->w * 0.5 - std::fabs(dx * -fz + dz * fx), l->d * 0.5 - std::fabs(dx * fx + dz * fz));
			// Level under the building; where the lot is cut into a slope, the garden takes up the difference.
			const double level = l->y - widen * 0.04;
			const double edge = std::clamp(std::fabs(level - land) * 1.8, 1.5, std::max(1.5, std::min(l->w, l->d) * 0.22));
			land = lerp(land, level, smoothstep(0.0, edge, inside));
		}
	}
}

// What the ground of a settlement is covered with. Comes last in road_query.
void WorldGen::town_ground(double x, double z, RoadHit &hit) const {
	const bool by_street = hit.road && hit.road->in_town && hit.dist < hit.road->wide() + 45.0;
	if (!by_street && (!hit.place || hit.share < 0.6)) {
		if (hit.mown) {
			hit.town = 3;
		}
		return;
	}
	hit.town = 1;
	const int district = hit.lot ? hit.lot->district : (by_street ? hit.road->district : (int)town::OPEN);
	const bool centre = district == town::TOWN_CENTRE || district == town::CITY_CENTRE || district == town::OLD;
	if (hit.junction || (by_street && hit.dist < hit.road->wide() + 0.25)) {
		hit.town = 2;
	} else if (hit.lot) {
		switch (hit.lot->use) {
			case town::HOUSE:
			case town::PARK:
			case town::BARN:
			case town::CHURCH:
				break;
			case town::TERRACE:
			case town::APARTMENTS:
			case town::SCHOOL:
				hit.town = centre ? 3 : 1; // short grass where the building has no paving of its own
				break;
			default:
				hit.town = 2;
		}
	} else if (centre || district == town::INDUSTRY) {
		hit.town = by_street && hit.dist < hit.road->wide() + 9.0 ? 3 : 1; // gaps between plots are lawns, not mud
	}
	if (hit.town == 1 && hit.mown) {
		hit.town = 3;
	}
	if (hit.town >= 2) {
		return;
	}
	// The rounded corners of junctions, which reach past the streets' own pavements.
	auto it = node_buckets.find(key(ifloor(x / BUCKET), ifloor(z / BUCKET)));
	if (it != node_buckets.end()) {
		for (const NodeInfo *n : it->second) {
			if (n->district > 0 && (x - n->x) * (x - n->x) + (z - n->z) * (z - n->z) < (std::max((double)n->radius, (double)n->core) + 1.5) * (std::max((double)n->radius, (double)n->core) + 1.5)) {
				hit.town = 3;
				return;
			}
		}
	}
}

// ---------------------------------------------------------------------------
// For the game
// ---------------------------------------------------------------------------

// Whether a place is within margin metres of tarmac. Not counted: the road with the key `own`, and with `home`
// whatever another cell owns, so that the answer is the same however much of the world is known. Caller holds the lock.
bool WorldGen::tarmac_here(double x, double z, double margin, Vector3i own, const Vector2i *home) const {
	const uint64_t bk = key(ifloor(x / BUCKET), ifloor(z / BUCKET));
	struct Near {
		const Road *road;
		double far; // metres past its kerb
	};
	std::vector<Near> near;
	auto it = buckets.find(bk);
	if (it != buckets.end()) {
		for (const SegRef &sr : it->second) {
			const Road *r = sr.road;
			if (home && (r->ci != home->x || r->cj != home->y)) {
				continue;
			}
			const double ax = r->x[sr.idx], az = r->z[sr.idx], bx = r->x[sr.idx + 1] - ax, bz = r->z[sr.idx + 1] - az, len2 = bx * bx + bz * bz;
			const double t = len2 > 1e-9 ? clamp01(((x - ax) * bx + (z - az) * bz) / len2) : 0.0;
			const double far = std::hypot(x - ax - bx * t, z - az - bz * t) - r->half_width - (r->in_town ? r->park : 0.0);
			if (far > 30.0 || (r->tunnel[sr.idx] && r->tunnel[sr.idx + 1])) {
				continue;
			}
			auto same = std::find_if(near.begin(), near.end(), [&](const Near &e) { return e.road == r; });
			if (same == near.end()) {
				near.push_back({ r, far });
			} else {
				same->far = std::min(same->far, far);
			}
		}
	}
	for (const Near &e : near) {
		if (e.far < margin && !(e.road->ci == own.x && e.road->cj == own.y && e.road->dir == own.z)) {
			return true;
		}
	}
	auto nit = node_buckets.find(bk);
	if (nit == node_buckets.end()) {
		return false;
	}
	for (const NodeInfo *np : nit->second) {
		if (home && (np->ci != home->x || np->cj != home->y)) {
			continue;
		}
		const double dx = x - np->x, dz = z - np->z, d = std::hypot(dx, dz);
		const bool round = np->control == town::ROUNDABOUT && np->ring > 0.0;
		if (d < (round ? np->ring + 3.8 : np->core) + margin) {
			return true;
		}
		if (np->dead_end || d > np->radius + 20.0) {
			continue;
		}
		// Between two arms the kerb runs round the corner in a curve (build_street_tile): where the edges of
		// the two would meet, cut off as far as `cut` along both.
		for (size_t i = 0; i < np->arms.size(); i++) {
			for (size_t k = i + 1; k < np->arms.size(); k++) {
				const NodeInfo::Arm *arm[2] = { &np->arms[i], &np->arms[k] };
				double far[2] = { 1e9, 1e9 }, ax[2] = {}, az[2] = {};
				for (int e = 0; e < 2; e++) {
					for (const Near &o : near) {
						if (o.road->ci != arm[e]->ci || o.road->cj != arm[e]->cj || o.road->dir != arm[e]->n) {
							continue;
						}
						far[e] = o.far;
						// Which way it leaves, taken where the corner is and not at the very middle.
						const size_t count = o.road->x.size(), step = std::min<size_t>(count - 1, 3);
						const size_t q = arm[e]->starts ? step : count - 1 - step;
						const double lx = o.road->x[q] - np->x, lz = o.road->z[q] - np->z, l = std::max(std::hypot(lx, lz), 1e-6);
						ax[e] = lx / l;
						az[e] = lz / l;
					}
				}
				if (far[0] > 20.0 || far[1] > 20.0) {
					continue;
				}
				const double sine = std::fabs(ax[0] * az[1] - az[0] * ax[1]), turn = std::atan2(sine, ax[0] * ax[1] + az[0] * az[1]);
				if (turn > 2.9 || sine < 0.12) {
					continue; // nearly straight on: no corner
				}
				// Only between the two: seen from the middle, inside the angle they make.
				const double mx = ax[0] + ax[1], mz = az[0] + az[1], m = std::max(std::hypot(mx, mz), 1e-6);
				if (dx * mx + dz * mz < d * m * std::cos(turn * 0.5)) {
					continue;
				}
				const double cut = 9.0 / std::max(std::tan(turn * 0.5), 0.3);
				const double u = std::max(far[1] - margin, 0.0) / (sine * cut), v = std::max(far[0] - margin, 0.0) / (sine * cut);
				if (std::sqrt(u) + std::sqrt(v) < 1.0) {
					return true;
				}
			}
		}
	}
	return false;
}

PackedByteArray WorldGen::on_tarmac(const PackedFloat64Array &places, double margin, Vector3i own) {
	const int64_t n = places.size() / 2;
	PackedByteArray out;
	out.resize(n);
	if (n == 0) {
		return out;
	}
	const double *p = places.ptr();
	double x0 = p[0], x1 = x0, z0 = p[1], z1 = z0;
	for (int64_t i = 1; i < n; i++) {
		x0 = std::min(x0, p[i * 2]);
		x1 = std::max(x1, p[i * 2]);
		z0 = std::min(z0, p[i * 2 + 1]);
		z1 = std::max(z1, p[i * 2 + 1]);
	}
	ensure_region(x0, z0, x1, z1);
	std::shared_lock<QuickLock> lock(mtx);
	uint8_t *w = out.ptrw();
	for (int64_t i = 0; i < n; i++) {
		w[i] = tarmac_here(p[i * 2], p[i * 2 + 1], margin, own, nullptr) ? 1 : 0;
	}
	return out;
}

Dictionary WorldGen::node_dict(const NodeInfo &n) {
	Dictionary d;
	Array arms;
	for (const NodeInfo::Arm &a : n.arms) {
		Array arm;
		arm.push_back(Vector3i((int32_t)a.ci, (int32_t)a.cj, a.n));
		arm.push_back(a.starts);
		arms.push_back(arm);
	}
	d["exists"] = n.exists;
	d["id"] = Vector3i((int32_t)n.ci, (int32_t)n.cj, n.k);
	d["x"] = n.x;
	d["z"] = n.z;
	d["y"] = n.y;
	d["type"] = n.type;
	d["radius"] = n.radius;
	d["core"] = n.core;
	d["control"] = n.control;
	d["ring"] = n.ring;
	d["district"] = n.district;
	d["dead_end"] = n.dead_end;
	d["gx"] = n.gx;
	d["gz"] = n.gz;
	d["arms"] = arms;
	return d;
}

Dictionary WorldGen::get_node(int64_t ci, int64_t cj, int64_t k) {
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	const NodeInfo *n = find_node(ci, cj, k);
	if (n) {
		return node_dict(*n);
	}
	Dictionary d;
	d["exists"] = false;
	return d;
}

// The open road beyond the last junction of a settlement, as far as its lots reach, at the height it will really have.
// Its other end is left as it comes: too far away to matter.
std::unique_ptr<WorldGen::Road> WorldGen::way_out(const Settlement &s, size_t arm) const {
	const Settlement::Way &w = s.ways[arm];
	const std::shared_ptr<const Road> raw = raw_road(w.ci, w.cj, w.dir);
	if (!raw) {
		return nullptr;
	}
	const auto &p = s.plan.pieces[arm];
	const double cut = p.empty() ? 0.0 : p.back().s1, reach = 600.0;
	auto r = w.starts ? cut_road(*raw, w.at + cut, std::min(w.at + cut + reach, raw->length)) : cut_road(*raw, std::max(w.at - cut - reach, 0.0), w.at - cut);
	NodeInfo &here = w.starts ? r->a : r->b, &there = w.starts ? r->b : r->a;
	here = town_node(s, p.empty() ? 0 : p.back().b);
	const size_t end = w.starts ? r->x.size() - 1 : 0;
	there = NodeInfo();
	there.x = r->x[end];
	there.z = r->z[end];
	there.y = r->y[end];
	settle_ends(*r, 60.0);
	return r;
}

// Puts each lot at the level of the pavement in front of it: the ground of a settlement is only known every
// twelve metres, and on a hill that is not near enough for a doorstep.
void WorldGen::settle_lots(Cell &out) const {
	std::unordered_map<int, const Road *> streets;
	for (const auto &r : out.roads) {
		streets[r->dir] = r.get();
	}
	for (size_t i = 0; i < out.places->size(); i++) {
		if (!(*out.places)[i]) {
			continue;
		}
		const Settlement &s = *(*out.places)[i];
		std::vector<std::unique_ptr<Road>> outside(s.ways.size());
		out.lots[i] = s.plan.lots;
		out.facilities[i] = s.plan.facilities;
		for (auto *list : { &out.lots[i], &out.facilities[i] }) {
			for (town::Lot &l : *list) {
				const Road *beside = nullptr;
				if (l.arm >= 0 && l.piece < 0) {
					// Beside the open road just outside the last junction.
					auto &made = outside[(size_t)l.arm];
					if (!made) {
						made = way_out(s, (size_t)l.arm);
					}
					beside = made.get();
				} else {
					auto it = streets.find(l.arm < 0 ? s.first_street + l.street : s.ways[(size_t)l.arm].first_piece + l.piece);
					beside = it == streets.end() ? nullptr : it->second;
				}
				if (!beside) {
					continue;
				}
				const Road &r = *beside;
				const double c = std::cos(l.yaw), t = std::sin(l.yaw);
				// A yard with its gate near one end (GATED in world_link.gd) has to meet the street there, not only at its corners.
				const double in = l.use == town::DEPOT ? 7.5 : l.use == town::BUS_DEPOT ? 7.75 : 0.0, gate = in > 0.0 && l.w > 40.0 ? 1.0 - in / (l.w * 0.5) : 0.0;
				double front[4];
				for (int k = 0; k < (gate > 0.0 ? 4 : 3); k++) {
					const double u = (k < 3 ? k - 1 : -gate) * l.w * 0.5, x = l.x + c * u + t * l.d * 0.5, z = l.z - t * u + c * l.d * 0.5;
					double best = 1e18;
					for (size_t q = 0; q + 1 < r.x.size(); q++) {
						const double ax = r.x[q], az = r.z[q], bx = r.x[q + 1] - ax, bz = r.z[q + 1] - az, len2 = bx * bx + bz * bz;
						const double g = len2 > 1e-9 ? clamp01(((x - ax) * bx + (z - az) * bz) / len2) : 0.0;
						const double dx = x - ax - bx * g, dz = z - az - bz * g, d = std::hypot(dx, dz);
						if (d < best) {
							best = d;
							const double lat = (dx * -bz + dz * bx) / std::max(std::sqrt(len2), 1e-9), most = r.wide();
							front[k] = lerp((double)r.y[q], (double)r.y[q + 1], g) + lerp((double)r.bank[q], (double)r.bank[q + 1], g) * std::clamp(lat, -most, most) + (r.pave > 0.0 ? 0.12 : -0.08);
						}
					}
				}
				if (gate > 0.0) {
					front[0] = front[1] + (front[3] - front[1]) / gate; // the line from the middle to this corner runs through the gate
				}
				switch (l.use) {
					case town::TERRACE:
					case town::APARTMENTS:
					case town::SHOP:
					case town::OFFICE:
					case town::TOWER:
					case town::HOTEL:
					case town::CAFE: {
						// These open onto the pavement: never lower than it, but for the upper end of a long front.
						const double low = std::min(std::max(front[0], front[2]), front[1] + 0.25);
						l.y = std::clamp(l.y, low, low + 0.15);
						break;
					}
					case town::BUS_STOP:
					case town::TAXI_RANK:
						l.y = front[1];
						break;
					default: {
						const double most = l.use == town::CHURCH ? 0.3 : std::clamp(l.d * 0.03, 0.3, 1.6); // a church has its door at the street
						l.y = std::clamp(l.y, front[1] - most, front[1] + most);
					}
				}
				l.front_l = std::clamp(front[0] - l.y, -4.0, 4.0);
				l.front_r = std::clamp(front[2] - l.y, -4.0, 4.0);
				l.front_m = std::clamp(front[1] - l.y, -4.0, 4.0);
			}
		}
	}
}

// The height of what is drawn at a place: the land, or the street, kerb and pavement on it, or the shoulder that
// falls away beside an open road. Not for junctions, whose shape is their own. Caller holds the lock.
// `corners` keeps what is known of the land's mesh from one call to the next.
double WorldGen::drawn_height(double x, double z, std::unordered_map<uint64_t, double> &corners) const {
	RoadHit hit;
	road_query(x, z, base_height(x, z), 0.0, hit);
	// The land is drawn in triangles, which cut corners where it bends: see build_chunk.
	const double step = CHUNK_BASE / CHUNK_N;
	const int64_t i = ifloor(x / step), j = ifloor(z / step);
	auto corner = [&](int64_t a, int64_t b) {
		auto it = corners.find(key(a, b));
		if (it == corners.end()) {
			it = corners.emplace(key(a, b), height_nolock((double)a * step, (double)b * step, 0.0, nullptr)).first;
		}
		return it->second;
	};
	const double u = x / step - (double)i, v = z / step - (double)j, a = corner(i, j), b = corner(i + 1, j), c = corner(i, j + 1), e = corner(i + 1, j + 1);
	double h;
	if ((i + j) & 1) {
		h = u + v < 1.0 ? a + u * (b - a) + v * (c - a) : e + (1.0 - u) * (c - e) + (1.0 - v) * (b - e);
	} else {
		h = u > v ? a + u * (b - a) + v * (e - b) : a + v * (c - a) + u * (e - c);
	}
	if (!hit.road || hit.on_bridge || hit.inside >= 0.0) {
		return h;
	}
	const Road &r = *hit.road;
	const double kerb = r.half_width + r.park, past = hit.dist - kerb;
	if (hit.dist >= r.wide() && !hit.junction && (past >= 1.6 || r.pave > 0.05)) {
		return h;
	}
	const double most = std::max(kerb, r.wide());
	const CurvePoint c0 = road_curve(r, std::clamp((double)hit.along, 0.0, (double)r.y.size() - 1.0)); // as its mesh is made
	const double edge = c0.y + c0.bank * std::clamp((double)hit.lateral, -most, most);
	return std::max(h, past <= 0.0 || hit.junction ? edge : r.pave > 0.05 ? edge + 0.12 : edge - (past < 0.4 ? past * 0.0875 : 0.035 + (past - 0.4) * 0.171));
}

// The same for many places at once, given round (ox, oz).
PackedFloat32Array WorldGen::drawn_heights(const PackedVector3Array &at, double ox, double oz) {
	PackedFloat32Array out;
	out.resize(at.size());
	if (at.is_empty()) {
		return out;
	}
	double x0 = 1e18, x1 = -1e18, z0 = 1e18, z1 = -1e18;
	for (int64_t i = 0; i < at.size(); i++) {
		x0 = std::min(x0, ox + at[i].x);
		x1 = std::max(x1, ox + at[i].x);
		z0 = std::min(z0, oz + at[i].z);
		z1 = std::max(z1, oz + at[i].z);
	}
	ensure_region(x0, z0, x1, z1);
	std::shared_lock<QuickLock> lock(mtx);
	float *w = out.ptrw();
	std::unordered_map<uint64_t, double> corners;
	for (int64_t i = 0; i < at.size(); i++) {
		w[i] = (float)drawn_height(ox + at[i].x, oz + at[i].z, corners);
	}
	return out;
}

// The ground before and under a lot as one sees it, for what lies on it: a grid of heights against y with the verge
// or the pavement in front, and for each column how far out the pavement and the carriageway begin, or 1e6.
// Given back: columns, rows, the first column and row, the steps between them, then the two distances for each
// column, then its heights at the back of the pavement, on the kerb, below it and 0.42 m out in the lane, then the
// heights of the grid row by row. Right along the street and out towards it, as in the building kit.
PackedFloat32Array WorldGen::lay_of_lot(double x, double z, double y, double yaw, double w, double d) {
	const double reach = 7.0, c = std::cos(yaw), t = std::sin(yaw);
	ensure_region(x - w - d - reach, z - w - d - reach, x + w + d + reach, z + w + d + reach);
	std::shared_lock<QuickLock> lock(mtx);
	const int nu = std::clamp((int)std::ceil(w / 1.5), 2, 40) + 1;
	const double u0 = -w * 0.5, du = w / (nu - 1), dn = 1.0, n0 = d * 0.5 - std::min(std::ceil(d), 17.0), n1 = d * 0.5 + reach;
	const int nn = (int)std::lround((n1 - n0) / dn) + 1;
	PackedFloat32Array out;
	out.resize(6 + nu * 6 + nu * nn);
	float *o = out.ptrw();
	o[0] = (float)nu;
	o[1] = (float)nn;
	o[2] = (float)u0;
	o[3] = (float)n0;
	o[4] = (float)du;
	o[5] = (float)dn;
	auto place = [&](double u, double n, double &px, double &pz) {
		px = x + c * u + t * n;
		pz = z - t * u + c * n;
	};
	std::unordered_map<uint64_t, double> corners;
	for (int i = 0; i < nu; i++) {
		// 0 the lot's side, 1 on the pavement or the hard shoulder of the lane, 2 on the carriageway.
		auto kind = [&](double n) {
			double px, pz;
			place(u0 + du * i, n, px, pz);
			RoadHit hit;
			road_query(px, pz, base_height(px, pz), 0.0, hit);
			if (!hit.road) {
				return 0;
			}
			return hit.junction || hit.dist <= hit.road->half_width + hit.road->park ? 2 : hit.dist <= hit.road->wide() ? 1 : 0;
		};
		double paved = 1e6, tarmac = 1e6;
		for (double n = d * 0.5 - 1.0; n < n1 && tarmac > 1e5; n += 0.2) {
			const int now = kind(n);
			for (int least = 1; least <= now; least++) {
				double &edge = least == 1 ? paved : tarmac;
				if (edge < 1e5) {
					continue;
				}
				// To a hand's breadth: a kerb is too high to miss.
				double before = n - 0.2, past = n;
				for (int k = 0; k < 4; k++) {
					const double mid = (before + past) * 0.5;
					(kind(mid) >= least ? past : before) = mid;
				}
				edge = before;
			}
		}
		o[6 + i] = (float)std::min(paved, tarmac);
		o[6 + nu + i] = (float)tarmac;
		const double edges[] = { std::min(paved, tarmac) + 0.06, tarmac - 0.06, tarmac + 0.06, tarmac + 0.42 };
		for (int k = 0; k < 4; k++) {
			double px, pz;
			place(u0 + du * i, edges[k], px, pz);
			o[6 + nu * (2 + k) + i] = edges[k] > 1e5 ? 0.0f : (float)(drawn_height(px, pz, corners) - y);
		}
		for (int k = 0; k < nn; k++) {
			double px, pz;
			place(u0 + du * i, n0 + dn * k, px, pz);
			o[6 + nu * 6 + k * nu + i] = (float)(drawn_height(px, pz, corners) - y);
		}
	}
	return out;
}

Dictionary WorldGen::lot_dict(const Settlement &s, const town::Lot &l, const Cell &cell, int64_t ci, int64_t cj, int64_t number) const {
	Dictionary d;
	Vector3i road((int32_t)ci, (int32_t)cj, 0);
	double along = l.along;
	int side = l.side;
	const Road *r = nullptr;
	if (l.arm < 0) {
		road.z = s.first_street + l.street;
		r = find_road(ci, cj, road.z);
	} else {
		const Settlement::Way &w = s.ways[(size_t)l.arm];
		if (l.piece >= 0) {
			road.z = w.first_piece + l.piece;
			r = find_road(ci, cj, road.z);
			if (!w.starts) {
				along = (r ? r->length : 0.0) - along;
				side = -side;
			}
		} else {
			// Beside the open road just outside the last junction.
			const auto &p = s.plan.pieces[(size_t)l.arm];
			along -= p.empty() ? 0.0 : p.back().s1;
			road = Vector3i((int32_t)w.ci, (int32_t)w.cj, part_number(w.ci, w.cj, w.dir, s.slot > 0 ? 1 : 0, w.starts));
			if (!w.starts) {
				// Its far end is this one. Its length needs only the plan at the other end.
				const std::shared_ptr<const Road> raw = raw_road(w.ci, w.cj, w.dir);
				const Part part = raw_parts(w.ci, w.cj, w.dir)[(size_t)(road.z - w.dir) / 4];
				double from = part.s0;
				std::shared_ptr<const Settlements> there = settlements(w.ci, w.cj);
				const Settlement *other = part.first > 1 ? nullptr : (*there)[part.first == 1 ? (size_t)w.dir + 1 : 0].get();
				for (size_t k = 0; other && k < other->ways.size(); k++) {
					const Settlement::Way &o = other->ways[k];
					if (o.ci == w.ci && o.cj == w.cj && o.dir == w.dir && o.starts) {
						const auto &q = other->plan.pieces[k];
						from = o.at + (q.empty() ? 0.0 : q.back().s1);
					}
				}
				double to = w.at - (p.empty() ? 0.0 : p.back().s1);
				if (raw) {
					const std::shared_ptr<const Eased> eased = eased_road(w.ci, w.cj, w.dir);
					from = eased->ease.along(from);
					to = eased->ease.along(to);
				}
				along = std::max((raw ? to - from : 0.0) - along, 0.0);
				side = -side;
			}
		}
	}
	d["x"] = l.x;
	d["z"] = l.z;
	d["y"] = l.y;
	d["yaw"] = l.yaw;
	d["w"] = l.w;
	d["d"] = l.d;
	d["use"] = l.use;
	d["seed"] = (int64_t)l.seed;
	d["road"] = road;
	d["along"] = along;
	d["side"] = side;
	d["district"] = l.district;
	d["front_l"] = l.front_l;
	d["front_r"] = l.front_r;
	d["front_m"] = l.front_m;
	if (l.kind < 0) {
		return d;
	}
	d["id"] = Vector3i((int32_t)ci, (int32_t)cj, (int32_t)number);
	d["kind"] = l.kind;
	int node = r ? (along < r->length * 0.5 ? r->a.k : r->b.k) : s.first_node;
	d["node"] = Vector3i((int32_t)ci, (int32_t)cj, node);
	const double fx = std::sin(l.yaw), fz = std::cos(l.yaw), sx = -fz, sz = fx; // to the street, and to the right as seen from the lot's back
	auto spot = [&](double u, double v, double yaw) {
		Dictionary p;
		p["x"] = l.x + sx * u + fx * v;
		p["z"] = l.z + sz * u + fz * v;
		p["y"] = l.y;
		p["yaw"] = yaw;
		return p;
	};
	if (l.kind == town::DEPOT) {
		// Doors along the front of the shed at the back: a lorry stands with its tail against
		// one and its nose to the street.
		Array bays;
		int count = std::clamp((int)((l.w - 22.0) / 5.2), 3, 9);
		double wall = -l.d * 0.5 + l.d * 0.3;
		for (int i = 0; i < count; i++) {
			bays.push_back(spot((i - (count - 1) * 0.5) * 5.2, wall, l.yaw));
		}
		d["bays"] = bays;
	} else if (l.kind == town::CAR_PARK || l.kind == town::SERVICES) {
		// Rows of spaces across the lot, noses in, with a lane for every two.
		Array spaces;
		const double SW = 2.6, SD = 5.0, LANE = 6.0;
		int across = std::max(1, (int)((l.w - 9.0) / SW));
		const double back = l.kind == town::SERVICES ? -l.d * 0.5 + 34.0 : -l.d * 0.5 + 0.5; // the building stands behind
		for (double v = l.d * 0.5 - 4.0; v - (SD * 2.0 + LANE) >= back; v -= SD * 2.0 + LANE + 0.4) {
			for (int row = 0; row < 2; row++) {
				double at = row == 0 ? v - SD * 0.5 : v - SD * 1.5 - LANE;
				for (int i = 0; i < across; i++) {
					Dictionary p = spot((i - (across - 1) * 0.5) * SW, at, row == 0 ? l.yaw : l.yaw + 3.14159265358979);
					p["w"] = SW;
					p["d"] = SD;
					spaces.push_back(p);
				}
			}
		}
		d["spaces"] = spaces;
	}
	return d;
}

// Everything one cell owns.
Dictionary WorldGen::get_cell(int64_t ci, int64_t cj) {
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<QuickLock> lock(mtx);
	Dictionary d, place;
	Array nodes, roads, places, lots, facilities, blocks;
	auto it = cells.find(key(ci, cj));
	if (it != cells.end()) {
		const Cell &cell = it->second;
		for (const auto &n : cell.nodes) {
			nodes.push_back(node_dict(*n));
		}
		for (const auto &r : cell.roads) {
			roads.push_back(r->dir);
		}
		for (size_t which = 0; which < cell.places->size(); which++) {
			const auto &sp = (*cell.places)[which];
			if (!sp) {
				continue;
			}
			const Settlement &s = *sp;
			Dictionary p;
			p["cell"] = Vector2i((int32_t)ci, (int32_t)cj);
			p["slot"] = s.slot;
			p["node"] = Vector3i((int32_t)ci, (int32_t)cj, s.first_node);
			p["type"] = s.middle.type;
			p["x"] = s.middle.x;
			p["z"] = s.middle.z;
			p["y"] = s.middle.y;
			p["radius"] = s.radius;
			p["style"] = s.style;
			p["population"] = (int64_t)(s.plan.lots.size() * (s.middle.type == 3 ? 21 : (s.middle.type == 2 ? 9 : 4)));
			places.push_back(p);
			if (s.slot == 0) {
				place = p;
			}
			// Streets that part at a sharp angle may run through a lot that was measured along only one of them:
			// nothing can be built there.
			const Vector2i home((int32_t)ci, (int32_t)cj);
			auto crossed = [&](const town::Lot &l, const Dictionary &q) {
				const Vector3i own = q["road"];
				if (!tarmac_here(l.x, l.z, std::hypot(l.w, l.d) * 0.5, own, &home)) {
					return false; // most of them: nothing else is near
				}
				const double c = std::cos(l.yaw), t = std::sin(l.yaw), hw = std::max(l.w * 0.5 - 0.05, 0.1), hd = std::max(l.d * 0.5 - 0.05, 0.1);
				const int nw = std::max(1, (int)std::ceil(hw / 3.0)), nd = std::max(1, (int)std::ceil(hd / 3.0));
				for (int a = -nw; a <= nw; a++) {
					for (int b = -nd; b <= nd; b++) {
						const double u = hw * a / nw, v = hd * b / nd;
						if (tarmac_here(l.x + c * u + t * v, l.z - t * u + c * v, 0.0, own, &home)) {
							return true;
						}
					}
				}
				return false;
			};
			// Nor where the lot's own street bends into its front.
			auto jutting = [&](const town::Lot &l) {
				const double c = std::cos(l.yaw), t = std::sin(l.yaw);
				for (double u : { -0.5, 0.5 }) {
					if (tarmac_here(l.x + c * l.w * u + t * l.d * 0.5, l.z - t * l.w * u + c * l.d * 0.5, 0.15, Vector3i(0, 0, -1), &home)) {
						return true;
					}
				}
				return false;
			};
			for (const town::Lot &l : cell.lots[which]) {
				Dictionary q = lot_dict(s, l, cell, ci, cj, 0);
				if (!crossed(l, q) && !jutting(l)) {
					lots.push_back(q);
				}
			}
			int64_t number = s.first_node;
			for (const town::Lot &l : cell.facilities[which]) {
				Dictionary q = lot_dict(s, l, cell, ci, cj, number++);
				if (!crossed(l, q)) {
					facilities.push_back(q);
				}
			}
			for (const town::Block &b : s.plan.blocks) {
				Dictionary q;
				PackedFloat64Array line;
				line.resize((int64_t)b.outline.size() * 2);
				double *w = line.ptrw();
				for (size_t i = 0; i < b.outline.size(); i++) {
					w[i * 2] = b.outline[i].x;
					w[i * 2 + 1] = b.outline[i].z;
				}
				q["outline"] = line;
				q["use"] = b.use;
				q["seed"] = (int64_t)b.seed;
				q["district"] = b.district;
				blocks.push_back(q);
			}
		}
	}
	if (it != cells.end()) {
		for (const auto &sp : it->second.services) {
			int64_t number = sp->first_node;
			for (const town::Lot &l : sp->plan.facilities) {
				facilities.push_back(lot_dict(*sp, l, it->second, ci, cj, number++));
			}
		}
		const Dictionary station = station_dict(ci, cj, it->second);
		if (!station.is_empty()) {
			facilities.push_back(station);
			facilities.push_back(station_rank(station));
		}
	}
	d["nodes"] = nodes;
	d["roads"] = roads;
	d["place"] = place;
	d["places"] = places;
	d["lots"] = lots;
	d["facilities"] = facilities;
	d["blocks"] = blocks;
	d["rails"] = it != cells.end() ? rail_dicts(it->second) : Array();
	d["rail_crossings"] = it != cells.end() ? level_dicts(it->second) : Array();
	return d;
}

} // namespace godot
