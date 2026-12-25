// Finds the way by road: A* over directed roads, so that turns can be told apart, one-way
// roads are kept to and nobody turns round in the road unless asked to. It keeps a light
// copy of the network of every cell it has looked at, apart from the full cells, so that a
// route across thirty kilometres costs little memory and planning again costs almost nothing.
#include "world_gen.h"

#include <algorithm>
#include <cmath>
#include <queue>

namespace godot {

namespace {
// The four ways in which a cell owns the road to a neighbour, as in world_network.cpp.
const int DI[4] = { 1, 0, 1, 1 };
const int DJ[4] = { 0, 1, 1, -1 };
const float LORRY_CLIMB = 0.13f; // about the most a lorry with a loaded trailer can climb
} // namespace

struct WorldGen::RouteCell {
	struct Edge {
		int32_t ci, cj;
		int n;
		int32_t aci, acj, ak, bci, bcj, bk;
		double length;
		double ax, az, bx, bz; // directions away from each end
		std::vector<double> line; // x and z of its points
		float limit, lane_width;
		float climb, drop; // the steepest stretch of some thirty metres up and down, going forward
		float bend; // radius of its tightest bend, in metres; 1000 when it is all but straight
		uint8_t kind, cls, lanes, rank;
		bool one_way, in_town, tight;
		int name;
		int32_t to_ci, to_cj;
		int district;
	};
	struct Node {
		double x, z, radius;
		int control, type;
		bool dead_end;
		std::vector<NodeInfo::Arm> arms;
	};
	std::unordered_map<int, Edge> edges;
	std::unordered_map<int, Node> nodes;
};

std::shared_ptr<const WorldGen::RouteCell> WorldGen::route_cell(int64_t ci, int64_t cj) const {
	{
		std::shared_lock<std::shared_mutex> lock(steps_mtx);
		auto it = route_cache.find(key(ci, cj));
		if (it != route_cache.end()) {
			return it->second;
		}
	}
	auto out = std::make_shared<RouteCell>();
	auto take = [&](const Cell &cell) {
		for (const auto &rp : cell.roads) {
			const Road &r = *rp;
			RouteCell::Edge e;
			e.ci = (int32_t)r.ci;
			e.cj = (int32_t)r.cj;
			e.n = r.dir;
			e.aci = (int32_t)r.a.ci;
			e.acj = (int32_t)r.a.cj;
			e.ak = r.a.k;
			e.bci = (int32_t)r.b.ci;
			e.bcj = (int32_t)r.b.cj;
			e.bk = r.b.k;
			e.length = r.length;
			for (size_t i = 0; i < r.x.size(); i++) {
				e.line.push_back(r.x[i]);
				e.line.push_back(r.z[i]);
			}
			const size_t n = r.x.size();
			auto away = [&](bool start, double &tx, double &tz) {
				// Taken a little way out, past the bend that a street may have at its mouth.
				const size_t from = start ? 0 : n - 1;
				double gone = 0.0;
				size_t i = from;
				while (gone < 14.0 && (start ? i + 1 < n : i > 0)) {
					const size_t j = start ? i + 1 : i - 1;
					gone += std::hypot(r.x[j] - r.x[i], r.z[j] - r.z[i]);
					i = j;
				}
				const double dx = r.x[i] - r.x[from], dz = r.z[i] - r.z[from], l = std::hypot(dx, dz) + 1e-9;
				tx = dx / l;
				tz = dz / l;
			};
			away(true, e.ax, e.az);
			away(false, e.bx, e.bz);
			e.bend = 1000.0f;
			for (size_t i = 2; i + 2 < n; i++) {
				const double ux = r.x[i] - r.x[i - 2], uz = r.z[i] - r.z[i - 2], vx = r.x[i + 2] - r.x[i], vz = r.z[i + 2] - r.z[i];
				const double turn = std::fabs(std::atan2(ux * vz - uz * vx, ux * vx + uz * vz));
				if (turn > 0.01) {
					e.bend = std::min(e.bend, (float)((std::hypot(ux, uz) + std::hypot(vx, vz)) * 0.5 / turn));
				}
			}
			e.climb = e.drop = 0.0f;
			for (size_t i = 0, k = 0; i < n; i++) {
				double run = 0.0;
				for (k = i; k + 1 < n && run < 28.0; k++) {
					run += std::hypot(r.x[k + 1] - r.x[k], r.z[k + 1] - r.z[k]);
				}
				if (run >= 28.0 || (i == 0 && run > 1.0)) {
					const float g = (float)((r.y[k] - r.y[i]) / run);
					e.climb = std::max(e.climb, g);
					e.drop = std::max(e.drop, -g);
				}
			}
			e.limit = r.speed_limit;
			e.lane_width = (float)r.lane_width;
			e.kind = (uint8_t)r.kind;
			e.cls = (uint8_t)r.cls;
			e.lanes = (uint8_t)r.lanes;
			e.rank = (uint8_t)r.rank;
			e.one_way = r.one_way;
			e.in_town = r.in_town;
			e.tight = r.in_town && r.half_width < 2.9;
			e.name = r.name;
			e.to_ci = (int32_t)r.to_ci;
			e.to_cj = (int32_t)r.to_cj;
			e.district = r.district;
			out->edges[r.dir] = std::move(e);
		}
		for (const auto &np : cell.nodes) {
			out->nodes[np->k] = { np->x, np->z, np->radius, np->control, np->type, np->dead_end, np->arms };
		}
	};
	bool have = false;
	{
		std::shared_lock<std::shared_mutex> lock(mtx);
		auto it = cells.find(key(ci, cj));
		if (it != cells.end()) {
			take(it->second);
			have = true;
		}
	}
	if (!have) {
		Cell made;
		make_cell(ci, cj, made);
		take(made);
	}
	std::unique_lock<std::shared_mutex> lock(steps_mtx);
	return route_cache.emplace(key(ci, cj), out).first->second;
}

// from, to: road keys. at, to_at: metres from the start of each. forward: the way the vehicle faces.
// to_side: 0 either side of the road will do, 1 or -1 to arrive going forward or back along it.
// to_node.z >= 0 asks for the way to a junction in place of a point on a road. profile: 0 car, 1 bus, 2 truck.
Dictionary WorldGen::plan_route(Vector3i from, double at, bool forward, Vector3i to, double to_at, int64_t to_side, Vector3i to_node, int64_t profile, double turn_cost, double drive_side, Array tight) const {
	Dictionary out;
	typedef RouteCell::Edge Edge;
	typedef RouteCell::Node Node;
	std::unordered_map<uint64_t, std::shared_ptr<const RouteCell>> hold;
	auto cell = [&](int64_t ci, int64_t cj) -> const RouteCell & {
		auto &p = hold[key(ci, cj)];
		if (!p) {
			p = route_cell(ci, cj);
		}
		return *p;
	};
	auto edge = [&](int64_t ci, int64_t cj, int n) -> const Edge * {
		const RouteCell &c = cell(ci, cj);
		auto it = c.edges.find(n);
		return it == c.edges.end() ? nullptr : &it->second;
	};
	auto node = [&](int64_t ci, int64_t cj, int k) -> const Node * {
		const RouteCell &c = cell(ci, cj);
		auto it = c.nodes.find(k);
		return it == c.nodes.end() ? nullptr : &it->second;
	};
	const bool heavy = profile == 2, bus = profile == 1;
	const bool with = drive_side > 0.0; // one-way roads run the other way where people keep left
	// Seconds to drive a length of a road.
	auto drive = [&](const Edge &e, double metres) {
		double v = e.limit / 3.6 * (e.in_town ? 0.72 : (e.kind == 2 ? 0.95 : 0.85));
		if (e.cls == 2) {
			v = std::min(v, 11.0);
		}
		if (profile > 0) {
			v = std::min(v, heavy ? 23.0 : 25.0);
		}
		double t = metres / std::max(v, 3.0);
		if (profile > 0 && (e.cls == 2 || e.tight || (e.in_town && e.rank == 4))) {
			t = t * (heavy ? 5.0 : 3.0) + 20.0; // only where there is no other way
		}
		if (heavy && std::max(e.climb, e.drop) > LORRY_CLIMB) {
			t = t * 4.0 + 240.0; // a loaded lorry goes a few kilometres round to keep off such a hill
		}
		return t;
	};
	// Turns the caller found too tight for its vehicle, each [road, driven forward, road after it, driven forward].
	struct Tight {
		Vector3i a, b;
		bool a_fwd, b_fwd;
	};
	std::vector<Tight> narrow;
	for (int64_t i = 0; i < tight.size(); i++) {
		const Array t = tight[i];
		if (t.size() == 4) {
			narrow.push_back({ t[0], t[2], (bool)t[1], (bool)t[3] });
		}
	}
	const Edge *first = edge(from.x, from.y, from.z);
	if (!first) {
		out["error"] = "Get onto a road first";
		return out;
	}
	const bool by_node = to_node.z >= 0;
	const Edge *last = by_node ? nullptr : edge(to.x, to.y, to.z);
	double gx = 0.0, gz = 0.0;
	if (by_node) {
		const Node *g = node(to_node.x, to_node.y, to_node.z);
		if (!g || g->arms.empty()) {
			out["error"] = "There is no road to that place";
			return out;
		}
		gx = g->x;
		gz = g->z;
	} else {
		const Node *g = last ? node(last->aci, last->acj, last->ak) : nullptr;
		const Node *h = last ? node(last->bci, last->bcj, last->bk) : nullptr;
		if (!g || !h) {
			out["error"] = "There is no road to that place";
			return out;
		}
		to_at = std::clamp(to_at, 0.0, last->length);
		const double t = last->length > 0.0 ? to_at / last->length : 0.0;
		gx = g->x + (h->x - g->x) * t;
		gz = g->z + (h->z - g->z) * t;
	}

	struct State {
		const Edge *e;
		bool fwd;
		int prev;
		double cost; // seconds until its far end, or until the goal for the last
		bool closed;
		bool goal;
	};
	std::vector<State> states;
	std::unordered_map<const Edge *, std::array<int, 2>> known;
	typedef std::pair<double, int> Item;
	std::priority_queue<Item, std::vector<Item>, std::greater<Item>> open;
	auto far_node = [&](const Edge &e, bool fwd) { return fwd ? node(e.bci, e.bcj, e.bk) : node(e.aci, e.acj, e.ak); };
	auto guess = [&](const Node &n) { return std::hypot(n.x - gx, n.z - gz) / (profile > 0 ? 25.0 : 31.0); };
	auto push_goal = [&](const Edge *e, bool fwd, int prev, double cost) {
		states.push_back({ e, fwd, prev, cost, false, true });
		open.push({ cost, (int)states.size() - 1 });
	};
	auto reach = [&](const Edge *e, bool fwd, int prev, double cost) {
		const Node *n = far_node(*e, fwd);
		if (!n) {
			return;
		}
		auto it = known.find(e);
		if (it == known.end()) {
			it = known.emplace(e, std::array<int, 2>{ -1, -1 }).first;
		}
		int &slot = it->second[fwd ? 1 : 0];
		if (slot >= 0 && states[(size_t)slot].cost <= cost) {
			return;
		}
		if (slot < 0 || states[(size_t)slot].closed) {
			if (slot >= 0) {
				return;
			}
			states.push_back({ e, fwd, prev, cost, false, false });
			slot = (int)states.size() - 1;
		} else {
			states[(size_t)slot].prev = prev;
			states[(size_t)slot].cost = cost;
		}
		open.push({ cost + guess(*n), slot });
	};
	auto side_cost = [&](bool fwd) { return to_side == 0 || (to_side > 0) == fwd ? 0.0 : (profile == 1 ? 3000.0 : (profile > 0 ? 400.0 : 25.0)); };
	at = std::clamp(at, 0.0, first->length);
	for (int turn = 0; turn < 2; turn++) {
		const bool fwd = turn == 0 ? forward : !forward;
		if (turn == 1 && (first->one_way || first->kind == 2)) {
			break;
		}
		const double extra = turn == 0 ? 0.0 : turn_cost;
		if (!by_node && last == first && (fwd ? to_at >= at : to_at <= at)) {
			push_goal(first, fwd, -1, extra + drive(*first, std::fabs(to_at - at)) + side_cost(fwd));
		}
		reach(first, fwd, -1, extra + drive(*first, fwd ? first->length - at : at));
	}
	int found = -1, visits = 0;
	while (!open.empty() && visits < 60000) {
		const Item top = open.top();
		open.pop();
		const int si = top.second;
		if (states[(size_t)si].closed) {
			continue;
		}
		states[(size_t)si].closed = true;
		const State s = states[(size_t)si];
		if (s.goal) {
			found = si;
			break;
		}
		visits++;
		const Node *n = far_node(*s.e, s.fwd);
		const int64_t nci = s.fwd ? s.e->bci : s.e->aci, ncj = s.fwd ? s.e->bcj : s.e->acj;
		const int nk = s.fwd ? s.e->bk : s.e->ak;
		if (by_node && nci == to_node.x && ncj == to_node.y && nk == to_node.z) {
			found = si;
			break;
		}
		const double ix = -(s.fwd ? s.e->bx : s.e->ax), iz = -(s.fwd ? s.e->bz : s.e->az);
		for (const NodeInfo::Arm &arm : n->arms) {
			const Edge *e = edge(arm.ci, arm.cj, arm.n);
			if (!e || (e->one_way && arm.starts != with)) {
				continue;
			}
			double wait = 0.0;
			if (n->control == town::MERGE) {
				const double ox = arm.starts ? e->ax : e->bx, oz = arm.starts ? e->az : e->bz;
				if (ix * ox + iz * oz < 0.3) {
					continue; // the other carriageway
				}
			}
			if (e == s.e && arm.starts != s.fwd) {
				if (n->arms.size() > 1 && n->control != town::ROUNDABOUT) {
					continue;
				}
				wait = 12.0;
				if (profile > 0 && n->control != town::ROUNDABOUT) {
					wait = n->dead_end ? 600.0 : 90.0; // the end of a street is too small for a bus or a lorry to turn in
				}
			} else if (n->arms.size() > 2) {
				const double ox = arm.starts ? e->ax : e->bx, oz = arm.starts ? e->az : e->bz;
				const double angle = std::atan2(ix * oz - iz * ox, ix * ox + iz * oz); // positive to the right
				wait = n->control == town::SIGNALS ? 11.0 : (n->control == town::ROUNDABOUT ? 5.0 : (n->control == town::MERGE ? 1.0 : 2.0));
				if (n->control != town::MERGE) {
					wait += std::fabs(angle) > 0.6 ? 3.0 : 0.0;
					wait += angle * drive_side < -0.6 && n->control != town::ROUNDABOUT ? 5.0 : 0.0; // across the traffic
					if (heavy && std::fabs(angle) > 1.9) {
						wait += 60.0; // too sharp for a long vehicle
					}
				}
			}
			for (const Tight &t : narrow) {
				if (t.a_fwd == s.fwd && t.b_fwd == arm.starts && t.a == Vector3i((int32_t)s.e->ci, (int32_t)s.e->cj, s.e->n) && t.b == Vector3i((int32_t)e->ci, (int32_t)e->cj, e->n)) {
					wait += 900.0; // only where there is no other way
				}
			}
			if (!by_node && e == last) {
				push_goal(e, arm.starts, si, s.cost + wait + drive(*e, arm.starts ? to_at : e->length - to_at) + side_cost(arm.starts));
			}
			reach(e, arm.starts, si, s.cost + wait + drive(*e, e->length));
		}
	}
	(void)bus;
	if (found < 0) {
		out["error"] = "No way through by road was found";
		return out;
	}
	std::vector<int> way;
	for (int i = found; i >= 0; i = states[(size_t)i].prev) {
		way.push_back(i);
	}
	std::reverse(way.begin(), way.end());
	Array legs;
	double length = 0.0, climb = 0.0, drop = 0.0, bend = 1000.0;
	for (size_t i = 0; i < way.size(); i++) {
		const State &s = states[(size_t)way[i]];
		const Edge &e = *s.e;
		Dictionary leg;
		leg["key"] = Vector3i(e.ci, e.cj, e.n);
		leg["forward"] = s.fwd;
		leg["length"] = e.length;
		leg["to"] = s.fwd ? Vector3i(e.bci, e.bcj, e.bk) : Vector3i(e.aci, e.acj, e.ak);
		leg["time"] = s.cost;
		leg["climb"] = s.fwd ? e.climb : e.drop; // rise per metre at the steepest place, as driven
		leg["drop"] = s.fwd ? e.drop : e.climb;
		leg["bend"] = e.bend;
		bend = std::min(bend, (double)e.bend);
		climb = std::max(climb, (double)(s.fwd ? e.climb : e.drop));
		drop = std::max(drop, (double)(s.fwd ? e.drop : e.climb));
		leg["limit"] = e.limit;
		leg["kind"] = e.kind;
		leg["lanes"] = e.lanes;
		leg["name_id"] = e.name;
		leg["rank"] = e.rank;
		leg["district"] = e.district;
		leg["in_town"] = e.in_town;
		leg["to_cell"] = Vector2i(e.to_ci, e.to_cj);
		length += e.length;
		if (i + 1 < way.size()) {
			// The turn at its end.
			const State &t = states[(size_t)way[i + 1]];
			const Node *n = far_node(e, s.fwd);
			const double ix = -(s.fwd ? e.bx : e.ax), iz = -(s.fwd ? e.bz : e.az);
			const double ox = t.fwd ? t.e->ax : t.e->bx, oz = t.fwd ? t.e->az : t.e->bz;
			leg["angle"] = std::atan2(ix * oz - iz * ox, ix * ox + iz * oz) * 57.29577951308232;
			leg["arms"] = (int64_t)n->arms.size();
			leg["control"] = n->control;
			if (n->control == town::ROUNDABOUT) {
				// Exits are counted round from the way in, in the direction traffic goes round.
				const double in = std::atan2(-iz, -ix);
				auto round = [&](double x, double z) {
					double a = (in - std::atan2(z, x)) * drive_side;
					a = std::fmod(a + 4.0 * 3.14159265358979, 2.0 * 3.14159265358979);
					return a < 0.02 ? 2.0 * 3.14159265358979 : a;
				};
				const double mine = round(ox, oz);
				int exit = 1;
				for (const NodeInfo::Arm &arm : n->arms) {
					const Edge *o = edge(arm.ci, arm.cj, arm.n);
					if (o && o != t.e && (o != s.e || arm.starts == s.fwd) && !(o->one_way && arm.starts != with) && round(arm.starts ? o->ax : o->bx, arm.starts ? o->az : o->bz) < mine - 1e-6) {
						exit++;
					}
				}
				leg["exit"] = exit;
			}
		}
		legs.push_back(leg);
	}
	const State &end = states[(size_t)found];
	out["legs"] = legs;
	out["time"] = end.cost;
	out["length"] = length;
	out["climb"] = climb; // the steepest of all its roads, whole roads counted at both ends
	out["drop"] = drop;
	out["bend"] = bend; // radius of the tightest bend along the roads themselves, not where they meet
	out["past"] = by_node ? 0.0 : (end.fwd ? end.e->length - to_at : to_at);
	out["x"] = gx;
	out["z"] = gz;
	out["visits"] = visits;
	return out;
}

// The village, town or city of a cell, without working out its streets: {} when there is none.
Dictionary WorldGen::get_place(int64_t ci, int64_t cj) const {
	Dictionary d;
	const NodeInfo n = place_at(ci, cj);
	// Nobody has settled where no road goes. (A place that could have a road always has one: see edge_exists().)
	bool road = false;
	for (int dir = 0; dir < 4 && !road; dir++) {
		NodeInfo a, b;
		road = edge_wanted(ci, cj, dir, a, b) || edge_wanted(ci - DI[dir], cj - DJ[dir], dir, a, b);
	}
	if (road && n.exists && n.type >= 1 && n.type <= 3) {
		d["type"] = n.type;
		d["x"] = n.x;
		d["z"] = n.z;
		d["radius"] = place_radius(ci, cj, n);
	}
	return d;
}

// The points of a road, x and z in turn, without loading its cell.
PackedFloat64Array WorldGen::road_line(int64_t ci, int64_t cj, int64_t dir) const {
	PackedFloat64Array out;
	const std::shared_ptr<const RouteCell> c = route_cell(ci, cj);
	auto it = c->edges.find((int)dir);
	if (it != c->edges.end()) {
		out.resize((int64_t)it->second.line.size());
		std::copy(it->second.line.begin(), it->second.line.end(), out.ptrw());
	}
	return out;
}

} // namespace godot
