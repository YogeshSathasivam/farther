// The planner of settlements: see world_town.h.

#include "world_town.h"

#include "../util/noise.h"

#include <algorithm>
#include <array>
#include <cmath>

using namespace fnoise;

namespace town {

namespace {

const double PI = 3.14159265358979323846;

inline Pt operator+(Pt a, Pt b) { return { a.x + b.x, a.z + b.z }; }
inline Pt operator-(Pt a, Pt b) { return { a.x - b.x, a.z - b.z }; }
inline Pt operator*(Pt a, double k) { return { a.x * k, a.z * k }; }
inline double dot(Pt a, Pt b) { return a.x * b.x + a.z * b.z; }
inline double cross(Pt a, Pt b) { return a.x * b.z - a.z * b.x; }
inline double len(Pt a) { return std::sqrt(a.x * a.x + a.z * a.z); }
inline Pt unit(Pt a) {
	double l = len(a);
	return l > 1e-9 ? Pt{ a.x / l, a.z / l } : Pt{ 1.0, 0.0 };
}
// To the right of the way a line runs, as everywhere in the game.
inline Pt right_of(Pt t) { return { -t.z, t.x }; }
inline double wrap(double a) {
	while (a > PI) {
		a -= 2.0 * PI;
	}
	while (a <= -PI) {
		a += 2.0 * PI;
	}
	return a;
}

struct Rng {
	uint64_t s;
	uint64_t next() {
		s += 0x9e3779b97f4a7c15ULL;
		uint64_t z = s;
		z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
		z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
		return z ^ (z >> 31);
	}
	double u() { return (double)(next() >> 11) * (1.0 / 9007199254740992.0); }
	double r(double a, double b) { return a + (b - a) * u(); }
	bool odds(double p) { return u() < p; }
	int below(int n) { return (int)(next() % (uint64_t)std::max(n, 1)); }
};

double line_length(const std::vector<Pt> &p) {
	double sum = 0.0;
	for (size_t i = 1; i < p.size(); i++) {
		sum += len(p[i] - p[i - 1]);
	}
	return sum;
}

// The point so many metres along a line, and the way the line runs there.
Pt point_on(const std::vector<Pt> &p, double s, Pt *way = nullptr) {
	size_t i = 1;
	double left = std::max(s, 0.0);
	double l = 0.0;
	for (; i < p.size(); i++) {
		l = len(p[i] - p[i - 1]);
		if (left <= l || i + 1 == p.size()) {
			break;
		}
		left -= l;
	}
	i = std::min(i, p.size() - 1);
	Pt d = p[i] - p[i - 1];
	if (way) {
		*way = unit(d);
	}
	return p[i - 1] + d * clamp01(l > 1e-9 ? left / l : 0.0);
}

// The radius of the tightest bend of a line.
double tightest(const std::vector<Pt> &p) {
	double least = 1e9;
	for (size_t i = 1; i + 1 < p.size(); i++) {
		const Pt a = p[i] - p[i - 1], b = p[i + 1] - p[i];
		const double turn = std::fabs(std::atan2(cross(a, b), dot(a, b)));
		least = std::min(least, (len(a) + len(b)) * 0.5 / std::max(turn, 1e-9));
	}
	return least;
}

// Takes the corners off a line until no bend is tighter than a radius, as far as its length allows.
// Its ends stay. A street that bends within its own width would fold over itself.
void open_bends(std::vector<Pt> &p, double radius) {
	if (tightest(p) >= radius) {
		return;
	}
	const double tight = radius * 1.06; // a little to spare for the curve drawn through the points
	for (int round = 0; round < 24; round++) {
		const double l = line_length(p);
		const int n = std::max(4, (int)std::lround(l / 3.0));
		std::vector<Pt> q;
		for (int i = 0; i <= n; i++) {
			q.push_back(point_on(p, l * i / n));
		}
		q.front() = p.front();
		q.back() = p.back();
		p = q;
		if (tightest(p) >= tight) {
			break;
		}
		for (int pass = 0; pass < 40; pass++) {
			for (int i = 1; i < n; i++) {
				const Pt a = p[i] - p[i - 1], b = p[i + 1] - p[i];
				const double turn = std::fabs(std::atan2(cross(a, b), dot(a, b))), most = (len(a) + len(b)) * 0.5 / tight;
				if (turn > most) {
					p[i] = p[i] + ((p[i - 1] + p[i + 1]) * 0.5 - p[i]) * (0.9 * (1.0 - most / turn));
				}
			}
		}
	}
}

double segment_distance2(Pt p, Pt a, Pt b) {
	Pt d = b - a;
	double l2 = dot(d, d);
	double t = l2 > 1e-12 ? clamp01(dot(p - a, d) / l2) : 0.0;
	Pt q = a + d * t - p;
	return dot(q, q);
}

// ---------------------------------------------------------------------------
// A plane map of lines, and the faces between them
// ---------------------------------------------------------------------------

struct Vert {
	Pt p;
	int half = -1; // one that starts here
	bool dead_end = false;
	bool big = false; // needs more room round it
};

struct Edge {
	std::vector<Pt> p;
	bool road = true;
	int arm = -1;
	double s0 = 0.0; // along the arm, at p[0]
	bool out = true; // runs outwards along the arm
	int rank = 3;
	int name = 0;
	double length = 0.0;
};

struct Half {
	int from = -1, next = -1, prev = -1, face = -1;
};

struct Face {
	int half = -1;
	int wish = -1;
	bool done = false;
	int grid = 0; // which grid of streets it belongs to
};

struct Map {
	std::vector<Vert> verts;
	std::vector<Edge> edges;
	std::vector<Half> halves; // 2e runs along edge e, 2e + 1 back
	std::vector<Face> faces;

	int add_vert(Pt p) {
		verts.push_back(Vert());
		verts.back().p = p;
		return (int)verts.size() - 1;
	}
	int add_edge(const std::vector<Pt> &p, bool road, int rank, int name) {
		Edge e;
		e.p = p;
		e.road = road;
		e.rank = rank;
		e.name = name;
		e.length = line_length(p);
		edges.push_back(e);
		halves.push_back(Half());
		halves.push_back(Half());
		return (int)edges.size() - 1;
	}
	int to(int h) const { return halves[h ^ 1].from; }

	// Puts a new vertex on an edge, so many metres from its first point.
	int split_edge(int e, double s) {
		Edge first = edges[e], second = edges[e];
		std::vector<Pt> p = first.p;
		Pt at = point_on(p, s);
		first.p.clear();
		second.p.clear();
		double gone = 0.0;
		first.p.push_back(p[0]);
		size_t i = 1;
		for (; i < p.size(); i++) {
			double l = len(p[i] - p[i - 1]);
			if (gone + l >= s - 1e-6) {
				break;
			}
			gone += l;
			first.p.push_back(p[i]);
		}
		if (len(first.p.back() - at) > 0.05 || first.p.size() < 2) {
			first.p.push_back(at);
		} else {
			first.p.back() = at;
		}
		second.p.push_back(at);
		for (; i < p.size(); i++) {
			if (second.p.size() == 1 && len(p[i] - at) < 0.05 && i + 1 < p.size()) {
				continue;
			}
			second.p.push_back(p[i]);
		}
		first.length = s;
		second.length = std::max(edges[e].length - s, 0.0);
		second.s0 = first.s0 + (first.out ? s : -s);
		int v = add_vert(at);
		int e2 = (int)edges.size();
		edges[e] = first;
		edges.push_back(second);
		halves.push_back(Half());
		halves.push_back(Half());
		int h = 2 * e, t = 2 * e + 1, h2 = 2 * e2, t2 = 2 * e2 + 1;
		int b = halves[t].from;
		halves[h2].from = v;
		halves[t2].from = b;
		halves[h2].face = halves[h].face;
		halves[t2].face = halves[t].face;
		int hn = halves[h].next, tp = halves[t].prev;
		if (hn == t) {
			// The end of a dead end.
			link(h, h2);
			link(h2, t2);
			link(t2, t);
		} else {
			link(h, h2);
			link(h2, hn);
			link(tp, t2);
			link(t2, t);
		}
		halves[t].from = v;
		if (verts[b].half == t) {
			verts[b].half = t2;
		}
		verts[v].half = h2;
		return v;
	}

	void link(int a, int b) {
		halves[a].next = b;
		halves[b].prev = a;
	}

	std::vector<int> cycle(int f) const {
		std::vector<int> out;
		int h = faces[f].half;
		do {
			out.push_back(h);
			h = halves[h].next;
		} while (h != faces[f].half && out.size() < 100000);
		return out;
	}

	int half_at(int f, int v) const {
		int h = faces[f].half, first = h;
		do {
			if (halves[h].from == v) {
				return h;
			}
			h = halves[h].next;
		} while (h != first);
		return -1;
	}

	// Divides a face by a line between two of its vertices. Returns the new edge;
	// the new face lies along it, the old one along its way back.
	int split_face(int f, int va, int vb, const std::vector<Pt> &p, bool road, int rank, int name) {
		int hp = half_at(f, va), hq = half_at(f, vb);
		if (hp < 0 || hq < 0 || hp == hq) {
			return -1;
		}
		int e = add_edge(p, road, rank, name);
		int h = 2 * e, t = 2 * e + 1;
		halves[h].from = va;
		halves[t].from = vb;
		int before_p = halves[hp].prev, before_q = halves[hq].prev;
		link(before_p, h);
		link(h, hq);
		link(before_q, t);
		link(t, hp);
		Face made = faces[f];
		made.half = h;
		faces.push_back(made);
		int nf = (int)faces.size() - 1;
		faces[f].half = t;
		int g = h;
		do {
			halves[g].face = nf;
			g = halves[g].next;
		} while (g != h);
		halves[t].face = f;
		return e;
	}

	// A dead end that runs into a face.
	int add_spur(int f, int va, const std::vector<Pt> &p, int rank, int name) {
		int hp = half_at(f, va);
		if (hp < 0) {
			return -1;
		}
		int e = add_edge(p, true, rank, name);
		int vb = add_vert(p.back());
		verts[vb].dead_end = true;
		int h = 2 * e, t = 2 * e + 1;
		halves[h].from = va;
		halves[t].from = vb;
		verts[vb].half = t;
		link(halves[hp].prev, h);
		link(h, t);
		link(t, hp);
		halves[h].face = halves[t].face = f;
		return e;
	}

	std::vector<int> halves_from(int v) const {
		std::vector<int> out;
		int h = verts[v].half, first = h;
		do {
			out.push_back(h);
			h = halves[h ^ 1].next;
		} while (h != first && out.size() < 64);
		return out;
	}
	int roads_from(int v) const {
		int n = 0;
		for (int h : halves_from(v)) {
			n += edges[h / 2].road;
		}
		return n;
	}

	std::vector<Pt> line_of(int h) const {
		std::vector<Pt> p = edges[h / 2].p;
		if (h & 1) {
			std::reverse(p.begin(), p.end());
		}
		return p;
	}

	// The way a line sets off, taken over its first few metres.
	Pt way_out(int h) const {
		const std::vector<Pt> &p = edges[h / 2].p;
		double l = edges[h / 2].length, d = std::min(12.0, l);
		return (h & 1) ? unit(point_on(p, l - d) - p.back()) : unit(point_on(p, d) - p[0]);
	}
};

struct Corner { // a point of a face's outline
	Pt p;
	int half;
	double s; // from where the half starts
};

std::vector<Corner> outline_of(const Map &m, int f) {
	std::vector<Corner> out;
	for (int h : m.cycle(f)) {
		const std::vector<Pt> &p = m.edges[h / 2].p;
		double s = 0.0;
		size_t n = p.size();
		for (size_t k = 0; k + 1 < n; k++) {
			Pt a = (h & 1) ? p[n - 1 - k] : p[k], b = (h & 1) ? p[n - 2 - k] : p[k + 1];
			out.push_back({ a, h, s });
			s += len(b - a);
		}
	}
	return out;
}

double area_of(const std::vector<Corner> &o) {
	double sum = 0.0;
	for (size_t i = 0; i < o.size(); i++) {
		sum += cross(o[i].p, o[(i + 1) % o.size()].p);
	}
	return sum * 0.5;
}

bool inside(const std::vector<Corner> &o, Pt p) {
	bool in = false;
	for (size_t i = 0, j = o.size() - 1; i < o.size(); j = i++) {
		Pt a = o[i].p, b = o[j].p;
		if ((a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x) {
			in = !in;
		}
	}
	return in;
}

// ---------------------------------------------------------------------------

constexpr double SMALL_GROUND_W = 104.0, SMALL_GROUND_D = 88.0; // the least room for a stadium

struct Wish { // something the settlement has to have, and the block it wants
	int use;
	double w, d; // wanted
	double least_w, least_d;
	unsigned districts; // bits
	double from, to; // share of the way out from the middle
	int most_rank; // the least of streets it may stand on
	bool reserve; // big enough to keep a whole block back for
	int face = -1;
	bool met = false;
};

struct Shape { // what the blocks of a district are like
	double width, length; // of a block, middle to middle of its streets
	double bow; // how far streets bend, as a share of their length
};

struct Planner {
	const Input &in;
	Plan out;
	Map map;
	Rng rng;
	Pt c;
	double R;
	double sway = 0.0; // turns the pattern of districts
	double old_side = 0.0, works_side = 0.0, works_half = 0.0;
	double grid_share = 0.0;
	double grid_angle[4] = { 0.0, 0.0, 0.0, 0.0 };
	double block_scale = 1.0;
	bool has_core = false;
	int names = 1;
	std::vector<double> rim; // how far it reaches, all round
	std::vector<Wish> wishes;
	int lanes_left = 0; // villages: streets still to be laid

	// Relief on a coarse grid, as it is and with its bumps smoothed away.
	double gx0 = 0.0, gz0 = 0.0;
	static constexpr double GS = 25.0;
	int gw = 0, gh = 0;
	std::vector<float> rough, soft, lift;
	std::vector<uint8_t> bad;

	explicit Planner(const Input &i) :
			in(i), rng{ i.seed }, c{ i.x, i.z }, R(i.radius) {}

	double grid_value(const std::vector<float> &g, double x, double z) const {
		double fx = std::clamp((x - gx0) / GS, 0.0, gw - 1.001), fz = std::clamp((z - gz0) / GS, 0.0, gh - 1.001);
		int i = (int)fx, j = (int)fz;
		double u = fx - i, v = fz - j;
		size_t k = (size_t)j * gw + i;
		return lerp(lerp((double)g[k], (double)g[k + 1], u), lerp((double)g[k + gw], (double)g[k + gw + 1], u), v);
	}
	bool is_bad(Pt p) const {
		int i = std::clamp((int)std::lround((p.x - gx0) / GS), 0, gw - 1), j = std::clamp((int)std::lround((p.z - gz0) / GS), 0, gh - 1);
		return bad[(size_t)j * gw + i] != 0;
	}
	double level(double x, double z) const { return grid_value(soft, x, z) + grid_value(lift, x, z); }

	void survey() {
		double reach = R * 1.2 + 130.0;
		gx0 = c.x - reach;
		gz0 = c.z - reach;
		gw = gh = (int)std::ceil(reach * 2.0 / GS) + 2;
		rough.resize((size_t)gw * gh);
		bad.assign((size_t)gw * gh, 0);
		for (int j = 0; j < gh; j++) {
			for (int i = 0; i < gw; i++) {
				double x = gx0 + i * GS, z = gz0 + j * GS, h = in.height(x, z);
				rough[(size_t)j * gw + i] = (float)h;
				bad[(size_t)j * gw + i] = in.wet(x, z, h) ? 1 : 0;
			}
		}
		// Keep a strip clear beside water.
		std::vector<uint8_t> wide = bad;
		for (int j = 0; j < gh; j++) {
			for (int i = 0; i < gw; i++) {
				if (bad[(size_t)j * gw + i]) {
					for (int dj = -1; dj <= 1; dj++) {
						for (int di = -1; di <= 1; di++) {
							int a = i + di, b = j + dj;
							if (a >= 0 && b >= 0 && a < gw && b < gh) {
								wide[(size_t)b * gw + a] = 1;
							}
						}
					}
				}
			}
		}
		bad.swap(wide);
		soft = rough;
		std::vector<float> t(soft.size());
		for (int pass = 0; pass < 5; pass++) {
			for (int way = 0; way < 2; way++) {
				for (int j = 0; j < gh; j++) {
					for (int i = 0; i < gw; i++) {
						int a = way ? i : std::max(i - 1, 0), b = way ? i : std::min(i + 1, gw - 1);
						int e = way ? std::max(j - 1, 0) : j, f = way ? std::min(j + 1, gh - 1) : j;
						t[(size_t)j * gw + i] = soft[(size_t)j * gw + i] * 0.5f + (soft[(size_t)e * gw + a] + soft[(size_t)f * gw + b]) * 0.25f;
					}
				}
				soft.swap(t);
			}
		}
		for (int j = 1; j + 1 < gh; j++) {
			for (int i = 1; i + 1 < gw; i++) {
				size_t k = (size_t)j * gw + i;
				double sx = (soft[k + 1] - soft[k - 1]) / (2.0 * GS), sz = (soft[k + gw] - soft[k - gw]) / (2.0 * GS);
				if (sx * sx + sz * sz > 0.15 * 0.15) {
					bad[k] = 1;
				}
			}
		}
		// The roads from outside have levels of their own: the ground is eased towards them.
		lift.assign(soft.size(), 0.0f);
		std::vector<float> sum(soft.size(), 0.0f), count(soft.size(), 0.0f);
		for (const Arm &a : in.arms) {
			for (size_t k = 0; k < a.x.size() && a.s[k] < R * 1.3; k += 2) {
				int i = (int)std::lround((a.x[k] - gx0) / GS), j = (int)std::lround((a.z[k] - gz0) / GS);
				if (i < 0 || j < 0 || i >= gw || j >= gh) {
					continue;
				}
				sum[(size_t)j * gw + i] += (float)(a.y[k] - grid_value(soft, a.x[k], a.z[k]));
				count[(size_t)j * gw + i] += 1.0f;
			}
		}
		for (int pass = 0; pass < 90; pass++) {
			for (int j = 1; j + 1 < gh; j++) {
				for (int i = 1; i + 1 < gw; i++) {
					size_t k = (size_t)j * gw + i;
					lift[k] = count[k] > 0.0f ? sum[k] / count[k] : (lift[k - 1] + lift[k + 1] + lift[k - gw] + lift[k + gw]) * 0.2475f;
				}
			}
		}
	}

	double rim_at(double angle) const {
		double f = (angle / (2.0 * PI) - std::floor(angle / (2.0 * PI))) * rim.size();
		size_t i = (size_t)f % rim.size();
		return lerp(rim[i], rim[(i + 1) % rim.size()], f - std::floor(f));
	}
	double share_out(Pt p) const {
		Pt d = p - c;
		return len(d) / std::max(rim_at(std::atan2(d.z, d.x)), 1.0);
	}

	void find_rim() {
		const int N = 96;
		rim.resize(N);
		for (int k = 0; k < N; k++) {
			double a = 2.0 * PI * k / N;
			Pt d{ std::cos(a), std::sin(a) };
			double most = R * (0.9 + 0.34 * perlin(in.seed + 5, d.x * 1.4 + 9.0, d.z * 1.4) + 0.12 * perlin(in.seed + 6, d.x * 4.0, d.z * 4.0));
			double r = std::min(70.0, most);
			int held = 0;
			for (double q = r; q <= most; q += 20.0) {
				if (is_bad(c + d * q)) {
					if (++held >= 3) {
						break;
					}
				} else {
					held = 0;
					r = q;
				}
			}
			rim[k] = std::max(r, 60.0);
		}
		for (int pass = 0; pass < 3; pass++) {
			std::vector<double> t = rim;
			for (int k = 0; k < N; k++) {
				double a = t[(k + N - 1) % N], b = t[k], d = t[(k + 1) % N];
				rim[k] = std::min(b, (a + 2.0 * b + d) * 0.25);
			}
		}
	}

	// The rim and the roads from outside make the first faces.
	bool start() {
		struct Exit {
			double angle;
			int arm;
			Pt p;
			double s;
		};
		std::vector<Exit> exits;
		for (size_t k = 0; k < in.arms.size(); k++) {
			const Arm &a = in.arms[k];
			for (size_t i = 1; i < a.x.size(); i++) {
				Pt p{ a.x[i], a.z[i] };
				double ang = std::atan2(p.z - c.z, p.x - c.x);
				if (len(p - c) >= rim_at(ang) || i + 1 == a.x.size()) {
					exits.push_back({ ang, (int)k, p, a.s[i] });
					break;
				}
			}
		}
		// Streets of its own where there is a wide gap between them.
		double widest = in.type == 1 ? 2.9 : 2.2;
		for (int guard = 0; guard < 6; guard++) {
			std::sort(exits.begin(), exits.end(), [](const Exit &p, const Exit &q) { return p.angle < q.angle; });
			double best = 0.0, at = 0.0;
			for (size_t i = 0; i < exits.size(); i++) {
				double gap = i + 1 < exits.size() ? exits[i + 1].angle - exits[i].angle : exits[0].angle + 2.0 * PI - exits[i].angle;
				if (gap > best) {
					best = gap;
					at = exits[i].angle + gap * rng.r(0.42, 0.58);
				}
			}
			if (exits.size() >= 2 && best < widest) {
				break;
			}
			at = wrap(at);
			double r = rim_at(at);
			exits.push_back({ at, -1, c + Pt{ std::cos(at), std::sin(at) } * r, r });
		}
		for (size_t i = 0; i < exits.size(); i++) {
			double gap = i + 1 < exits.size() ? exits[i + 1].angle - exits[i].angle : exits[0].angle + 2.0 * PI - exits[i].angle;
			if (gap < 0.12) {
				return false; // two roads on top of each other: leave it a plain junction
			}
		}
		size_t n = exits.size();
		std::vector<int> v(n);
		for (size_t i = 0; i < n; i++) {
			v[i] = map.add_vert(exits[i].p);
			map.verts[v[i]].big = true;
		}
		map.faces.push_back(Face()); // outside
		map.faces.push_back(Face()); // inside
		std::vector<int> arc(n);
		for (size_t i = 0; i < n; i++) {
			const Exit &a = exits[i], &b = exits[(i + 1) % n];
			double gap = i + 1 < n ? b.angle - a.angle : b.angle + 2.0 * PI - a.angle;
			std::vector<Pt> p;
			int steps = std::max(3, (int)std::ceil(gap * R / 40.0));
			double ra = len(a.p - c) / rim_at(a.angle), rb = len(b.p - c) / rim_at(b.angle);
			p.push_back(a.p);
			for (int k = 1; k < steps; k++) {
				double t = (double)k / steps, ang = a.angle + gap * t;
				p.push_back(c + Pt{ std::cos(ang), std::sin(ang) } * (rim_at(ang) * lerp(ra, rb, t)));
			}
			p.push_back(b.p);
			arc[i] = map.add_edge(p, false, 9, 0);
			map.halves[2 * arc[i]].from = v[i];
			map.halves[2 * arc[i] + 1].from = v[(i + 1) % n];
			map.halves[2 * arc[i]].face = 1;
			map.halves[2 * arc[i] + 1].face = 0;
			map.verts[v[i]].half = 2 * arc[i];
		}
		for (size_t i = 0; i < n; i++) {
			map.link(2 * arc[i], 2 * arc[(i + 1) % n]);
			map.link(2 * arc[(i + 1) % n] + 1, 2 * arc[i] + 1);
		}
		map.faces[0].half = 2 * arc[0] + 1;
		map.faces[1].half = 2 * arc[0];
		auto spoke = [&](const Exit &x) {
			std::vector<Pt> p;
			if (x.arm >= 0) {
				const Arm &a = in.arms[x.arm];
				for (size_t i = 0; i < a.x.size() && a.s[i] <= x.s + 1e-6; i++) {
					p.push_back({ a.x[i], a.z[i] });
				}
				p[0] = c;
			} else {
				double l = len(x.p - c);
				Pt d = unit(x.p - c), side = right_of(d);
				double bow = rng.r(-0.05, 0.05) * l;
				int steps = std::max(3, (int)std::ceil(l / 12.0));
				for (int k = 0; k <= steps; k++) {
					double t = (double)k / steps;
					p.push_back(c + d * (l * t) + side * (bow * std::sin(PI * t)));
				}
			}
			return p;
		};
		// The first two make one line right through the middle.
		size_t second = n / 2;
		std::vector<Pt> p = spoke(exits[0]), q = spoke(exits[second]);
		double la = line_length(p);
		std::reverse(p.begin(), p.end());
		p.insert(p.end(), q.begin() + 1, q.end());
		int e = map.split_face(1, v[0], v[second], p, true, 0, 0);
		int middle = map.split_edge(e, la);
		map.verts[middle].big = true;
		int e2 = map.halves[map.verts[middle].half].from == middle ? map.verts[middle].half / 2 : e;
		auto dress = [&](int edge, const Exit &x, bool out) {
			Edge &g = map.edges[edge];
			g.arm = x.arm;
			g.out = out;
			g.s0 = out ? 0.0 : x.s;
			g.rank = x.arm >= 0 ? 0 : (in.type == 1 ? 3 : 2);
			g.name = x.arm >= 0 ? 100000 + x.arm : names++;
		};
		dress(e, exits[0], false);
		dress(e2, exits[second], true);
		for (size_t i = 0; i < n; i++) {
			if (i == 0 || i == second) {
				continue;
			}
			int f = map.halves[2 * arc[i]].face;
			int g = map.split_face(f, middle, v[i], spoke(exits[i]), true, 0, 0);
			if (g < 0) {
				return false;
			}
			dress(g, exits[i], true);
		}
		// Streets of its own stop short of the edge.
		for (size_t i = 0; i < n; i++) {
			if (exits[i].arm < 0) {
				for (int h : map.halves_from(v[i])) {
					Edge &g = map.edges[h / 2];
					if (g.road) {
						double keep = g.length * rng.r(0.82, 0.93);
						int end = map.split_edge(h / 2, (h & 1) ? keep : g.length - keep);
						map.verts[end].dead_end = true;
						for (int k : map.halves_from(end)) {
							if (map.to(k) == v[i]) {
								map.edges[k / 2].road = false;
							}
						}
						break;
					}
				}
			}
		}
		return true;
	}

	// Whether a street could run along a line: not too steep, and dry.
	bool passable(const std::vector<Pt> &p, double steepest) const {
		double gone = 0.0, last = level(p[0].x, p[0].z);
		for (size_t i = 1; i < p.size(); i++) {
			if (is_bad(p[i]) && in.type != 1) {
				return false;
			}
			gone += len(p[i] - p[i - 1]);
			if (gone >= 24.0 || i + 1 == p.size()) {
				double y = level(p[i].x, p[i].z);
				if (std::fabs(y - last) > gone * steepest + 0.3) {
					return false;
				}
				last = y;
				gone = 0.0;
			}
		}
		return true;
	}

	// The point where a spoke is so far from the middle; -1 if it is not that long.
	int cut_spoke(int spoke_half, double r) {
		// Walk outwards from the middle along the same road.
		int h = spoke_half;
		int name = map.edges[h / 2].name;
		for (int guard = 0; guard < 400; guard++) {
			const Edge &e = map.edges[h / 2];
			if (!e.road) {
				return -1;
			}
			std::vector<Pt> p = map.line_of(h);
			double gone = 0.0;
			for (size_t i = 1; i < p.size(); i++) {
				double a = len(p[i - 1] - c), b = len(p[i] - c), l = len(p[i] - p[i - 1]);
				if (a <= r && b > r) {
					double s = gone + l * (r - a) / std::max(b - a, 1e-9);
					if (s < 30.0) {
						return halves_from_ok(map.halves[h].from) ? map.halves[h].from : -1;
					}
					if (e.length - s < 30.0) {
						int v = map.to(h);
						return map.verts[v].dead_end ? -1 : v;
					}
					return map.split_edge(h / 2, (h & 1) ? e.length - s : s);
				}
				gone += l;
			}
			int v = map.to(h), next = -1;
			for (int k : map.halves_from(v)) {
				if ((k ^ 1) != h && map.edges[k / 2].name == name && map.edges[k / 2].road) {
					next = k;
				}
			}
			if (next < 0) {
				return -1;
			}
			h = next;
		}
		return -1;
	}
	bool halves_from_ok(int v) const { return map.roads_from(v) <= 3; }

	// A ring road, at a share of the way out. Bits of it are left out where the ground is bad.
	void lay_ring(double share, int rank, double wobble, double skip) {
		int name = names++;
		std::vector<int> spokes = map.halves_from(0 + middle_vert);
		std::sort(spokes.begin(), spokes.end(), [&](int a, int b) {
			Pt p = map.way_out(a), q = map.way_out(b);
			return std::atan2(p.z, p.x) < std::atan2(q.z, q.x);
		});
		auto radius_at = [&](double a) {
			double r = std::min(rim_at(a) * share * 1.12, R * share) * (1.0 + wobble * perlin(in.seed + 31 + rank, std::cos(a) * 1.7 + share * 9.0, std::sin(a) * 1.7));
			return std::max(r, 75.0);
		};
		std::vector<int> cut;
		for (int h : spokes) {
			Pt far = point_on(map.line_of(h), std::min(map.edges[h / 2].length, R * share)) - c;
			cut.push_back(cut_spoke(h, radius_at(std::atan2(far.z, far.x))));
		}
		size_t n = spokes.size();
		for (size_t i = 0; i < n; i++) {
			int va = cut[i], vb = cut[(i + 1) % n];
			if (va < 0 || vb < 0 || va == vb || rng.odds(skip)) {
				continue;
			}
			Pt a = map.verts[va].p - c, b = map.verts[vb].p - c;
			double aa = std::atan2(a.z, a.x), ab = std::atan2(b.z, b.x), gap = ab - aa;
			if (gap <= 0.0) {
				gap += 2.0 * PI;
			}
			double fa = len(a) / radius_at(aa), fb = len(b) / radius_at(ab);
			std::vector<Pt> p;
			int steps = std::max(4, (int)std::ceil(gap * len(a) / 11.0));
			for (int k = 0; k <= steps; k++) {
				double t = (double)k / steps, ang = aa + gap * t;
				p.push_back(c + Pt{ std::cos(ang), std::sin(ang) } * (radius_at(ang) * lerp(fa, fb, t)));
			}
			p.front() = map.verts[va].p;
			p.back() = map.verts[vb].p;
			if (!passable(p, 0.11) || line_length(p) < 70.0) {
				continue;
			}
			int f = common_face(va, vb, p[p.size() / 2]);
			if (f < 0) {
				continue;
			}
			map.split_face(f, va, vb, p, true, rank, name);
			map.verts[va].big = map.verts[vb].big = true;
		}
	}

	int common_face(int va, int vb, Pt inside_of) const {
		for (int h : map.halves_from(va)) {
			int f = map.halves[h].face;
			if (f > 0 && map.half_at(f, vb) >= 0 && inside(outline_of(map, f), inside_of)) {
				return f;
			}
		}
		return -1;
	}

	int middle_vert = 0;

	int district_at(Pt p) const {
		if (in.type == 1) {
			return VILLAGE;
		}
		double out_share = share_out(p);
		Pt d = p - c;
		double a = std::atan2(d.z, d.x);
		if (works_half > 0.0 && out_share > (in.type == 3 ? 0.52 : 0.6) && std::fabs(wrap(a - works_side)) < works_half) {
			return INDUSTRY;
		}
		double n = 0.09 * perlin(in.seed + 71, p.x / 300.0, p.z / 300.0);
		out_share += n;
		if (in.type == 2) {
			return out_share < 0.4 ? TOWN_CENTRE : SUBURB;
		}
		if (out_share < 0.2 && has_core) {
			return OLD;
		}
		if (out_share < 0.36) {
			return std::fabs(wrap(a - old_side)) < 0.9 ? OLD : CITY_CENTRE;
		}
		if (out_share < 0.62) {
			return FLATS;
		}
		return SUBURB;
	}

	Shape shape_of(int district) const {
		Shape s{ 80.0, 160.0, 0.05 };
		switch (district) {
			case OLD:
				s = { 52.0, 92.0, 0.10 };
				break;
			case CITY_CENTRE:
				s = { 68.0, 118.0, 0.03 };
				break;
			case TOWN_CENTRE:
				s = { 62.0, 120.0, 0.07 };
				break;
			case FLATS:
				s = { 82.0, 150.0, 0.04 };
				break;
			case SUBURB:
				s = { 82.0, 195.0, 0.12 };
				break;
			case INDUSTRY:
				s = { 135.0, 260.0, 0.02 };
				break;
			case VILLAGE:
				s = { 95.0, 170.0, 0.12 };
				break;
		}
		s.width *= block_scale;
		s.length *= block_scale;
		return s;
	}

	struct Hit {
		int half = -1;
		double s = 0.0;
		int vert = -1; // when it lands on one
		bool edge_of_town = false;
		Pt p, inward;
	};

	// Where a street may join the outline of a face, near a point on it.
	bool settle_hit(const std::vector<Corner> &o, size_t i, Pt at, Pt way, double snap, Hit &hit) const {
		int h = o[i].half;
		const Edge &e = map.edges[h / 2];
		hit.half = h;
		hit.s = o[i].s + len(at - o[i].p);
		hit.p = at;
		Pt along = unit(o[(i + 1) % o.size()].p - o[i].p);
		hit.inward = right_of(along);
		hit.edge_of_town = !e.road;
		if (!e.road) {
			return hit.s > 6.0 && e.length - hit.s > 6.0;
		}
		bool first = hit.s < e.length - hit.s;
		double d = first ? hit.s : e.length - hit.s;
		int v = first ? map.halves[h].from : map.to(h);
		double room = map.verts[v].big ? 62.0 : 40.0;
		if (in.type == 1) {
			room = map.verts[v].big ? 45.0 : 34.0;
		}
		if (d < snap && !map.verts[v].dead_end && !map.verts[v].big && map.roads_from(v) == 3) {
			// Straight across from a street on the other side, if the corners are not too sharp.
			int on = first ? h : map.halves[h].next, back = map.halves[on].prev ^ 1;
			Pt a = map.way_out(on), b = map.way_out(back);
			if (dot(a, way) < 0.55 && dot(b, way) < 0.55) {
				hit.vert = v;
				hit.p = map.verts[v].p;
				hit.inward = way;
				return true;
			}
		}
		if (d < room) {
			return false;
		}
		return dot(hit.inward, way) > 0.6;
	}

	std::vector<Pt> bend(const Hit &a, const Hit &b, double bow, double square = 1.0) const {
		Pt chord = b.p - a.p;
		double l = len(chord);
		Pt d = chord * (1.0 / l), side = right_of(d);
		// Set off squarely from the street at each end.
		Pt ta = unit((a.edge_of_town ? d : a.inward) * square + d * 0.5 + side * (bow * 3.0));
		Pt tb = unit((b.edge_of_town ? d * -1.0 : b.inward) * square - d * 0.5 + side * (bow * 3.0)) * -1.0;
		double k = l * (1.0 + std::fabs(bow));
		int steps = std::max(3, (int)std::ceil(l / 9.0));
		std::vector<Pt> p;
		for (int i = 0; i <= steps; i++) {
			double t = (double)i / steps, t2 = t * t, t3 = t2 * t;
			p.push_back(a.p * (2 * t3 - 3 * t2 + 1) + ta * (k * (t3 - 2 * t2 + t)) + b.p * (-2 * t3 + 3 * t2) + tb * (k * (t3 - t2)));
		}
		return p;
	}

	bool clear_of(const std::vector<Corner> &o, const std::vector<Pt> &p, double room) const {
		double l = line_length(p), gone = 0.0;
		for (size_t k = 1; k + 1 < p.size(); k++) {
			gone += len(p[k] - p[k - 1]);
			double near = std::min(gone, l - gone);
			double want = std::min(room, near * 0.62);
			for (size_t i = 0; i < o.size(); i++) {
				if (map.edges[o[i].half / 2].road && segment_distance2(p[k], o[i].p, o[(i + 1) % o.size()].p) < want * want) {
					return false;
				}
			}
			if (!inside(o, p[k])) {
				return false;
			}
		}
		return true;
	}

	// Puts the vertex for a hit on the map. Another hit on the same edge is moved along.
	int place(Hit &hit, Hit *other) {
		if (hit.vert >= 0) {
			return hit.vert;
		}
		int e = hit.half / 2;
		double l = map.edges[e].length;
		double s = (hit.half & 1) ? l - hit.s : hit.s;
		int e2 = (int)map.edges.size();
		int v = map.split_edge(e, s);
		if (other && other->vert < 0 && other->half / 2 == e) {
			double q = (other->half & 1) ? l - other->s : other->s;
			if (q > s) {
				other->half = 2 * e2;
				other->s = q - s;
			} else {
				other->half = 2 * e;
				other->s = q;
			}
		}
		return v;
	}

	// Tries to lay a street across a face along a line. On success the face is divided.
	bool divide(int f, const std::vector<Corner> &o, Pt through, Pt way, const Shape &shape, double bow, double snap, int rank, int &made) {
		if (!inside(o, through)) {
			return false;
		}
		double ahead = 1e18, behind = -1e18;
		size_t ia = 0, ib = 0;
		for (size_t i = 0; i < o.size(); i++) {
			Pt a = o[i].p, d = o[(i + 1) % o.size()].p - a;
			double k = cross(way, d);
			if (std::fabs(k) < 1e-9) {
				continue;
			}
			double t = cross(a - through, d) / k, u = cross(a - through, way) / k;
			if (u < 0.0 || u > 1.0) {
				continue;
			}
			if (t > 0.0 && t < ahead) {
				ahead = t;
				ib = i;
			} else if (t <= 0.0 && t > behind) {
				behind = t;
				ia = i;
			}
		}
		if (ahead > 1e17 || behind < -1e17 || ahead - behind < shape.width * 0.62) {
			return false;
		}
		Hit a, b;
		if (!settle_hit(o, ia, through + way * behind, way, snap, a) || !settle_hit(o, ib, through + way * ahead, way * -1.0, snap, b)) {
			return false;
		}
		if ((a.edge_of_town && b.edge_of_town) || (a.vert >= 0 && a.vert == b.vert)) {
			return false;
		}
		if (a.half == b.half && std::fabs(a.s - b.s) < 60.0) {
			return false;
		}
		std::vector<Pt> p = bend(a, b, bow);
		double room = shape.width * 0.42;
		auto good = [&]() { return tightest(p) > 17.0 && clear_of(o, p, room) && passable(p, 0.115); };
		if (!good()) {
			p = bend(a, b, 0.0);
			if (!good()) {
				p = bend(a, b, 0.0, 0.3); // straighter across
				if (!good()) {
					return false;
				}
			}
		}
		double l = line_length(p);
		double trim = rng.r(26.0, 44.0);
		bool dead = a.edge_of_town || b.edge_of_town;
		if (dead && l - trim < 60.0) {
			return false;
		}
		int va = place(a, &b), vb = place(b, nullptr);
		int e = map.split_face(f, va, vb, p, true, rank, names++);
		if (e < 0) {
			return false;
		}
		if (dead) {
			int v = map.split_edge(e, a.edge_of_town ? trim : l - trim);
			map.verts[v].dead_end = true;
			int far = a.edge_of_town ? va : vb;
			for (int h : map.halves_from(v)) {
				if (map.to(h) == far) {
					map.edges[h / 2].road = false;
				}
			}
		}
		made = (int)map.faces.size() - 1;
		return true;
	}

	struct Box {
		Pt mid, along, across;
		double l = 0.0, w = 0.0;
	};

	static Box box_at(const std::vector<Corner> &o, double angle) {
		Pt a{ std::cos(angle), std::sin(angle) }, b = right_of(a);
		double u0 = 1e18, u1 = -1e18, v0 = 1e18, v1 = -1e18;
		for (const Corner &q : o) {
			double u = dot(q.p, a), v = dot(q.p, b);
			u0 = std::min(u0, u);
			u1 = std::max(u1, u);
			v0 = std::min(v0, v);
			v1 = std::max(v1, v);
		}
		Box x;
		x.mid = a * ((u0 + u1) * 0.5) + b * ((v0 + v1) * 0.5);
		x.along = a;
		x.across = b;
		x.l = u1 - u0;
		x.w = v1 - v0;
		if (x.w > x.l) {
			std::swap(x.l, x.w);
			x.along = b;
			x.across = a * -1.0;
		}
		return x;
	}

	void divide_all() {
		std::vector<int> todo;
		for (size_t f = 1; f < map.faces.size(); f++) {
			todo.push_back((int)f);
		}
		while (!todo.empty() && map.edges.size() < 9000) {
			int f = todo.back();
			todo.pop_back();
			std::vector<Corner> o = outline_of(map, f);
			double area = std::fabs(area_of(o));
			Pt mid{ 0.0, 0.0 };
			int steep = 0;
			for (const Corner &q : o) {
				mid = mid + q.p;
			}
			mid = mid * (1.0 / o.size());
			int district = district_at(mid);
			// A big face takes the character of its outer part, where most of it lies.
			Shape shape = shape_of(district);
			Box box;
			bool grid = map.faces[f].grid > 0 && district != OLD && district != VILLAGE;
			if (grid) {
				box = box_at(o, grid_angle[map.faces[f].grid & 3]);
			} else {
				double least = 1e18;
				for (int k = 0; k < 12; k++) {
					Box b = box_at(o, PI * 0.5 * k / 12.0);
					if (b.l * b.w < least) {
						least = b.l * b.w;
						box = b;
					}
				}
			}
			for (int i = 0; i < 5; i++) {
				for (int j = 0; j < 3; j++) {
					steep += is_bad(box.mid + box.along * (box.l * (i - 2) * 0.2) + box.across * (box.w * (j - 1) * 0.3));
				}
			}
			if (area < shape.width * shape.width * 0.8) {
				continue;
			}
			// Something the place must have, that wants a block to itself.
			double out_share = share_out(box.mid);
			bool kept = false;
			for (size_t k = 0; k < wishes.size() && steep < 2; k++) {
				Wish &w = wishes[k];
				if (w.face >= 0 || !w.reserve || !(w.districts & (1u << district)) || out_share < w.from || out_share > w.to) {
					continue;
				}
				double big = std::max(w.w, w.d) + 26.0, small = std::min(w.w, w.d) + 26.0;
				if (box.l >= big && box.w >= small && box.l < big * 1.75 && box.w < small * 1.9 && area > box.l * box.w * 0.62) {
					w.face = f;
					map.faces[f].wish = (int)k;
					kept = true;
					break;
				}
			}
			if (kept) {
				continue;
			}
			if (in.type == 1 && lanes_left <= 0) {
				continue;
			}
			bool split = false;
			int made = -1;
			for (int turn = 0; turn < 2 && !split; turn++) {
				// First across the longer way, then along.
				bool across = turn == 0;
				double size = across ? box.l : box.w, most = across ? shape.length : shape.width * 1.95;
				if (size < most || (across && size < shape.width * 1.9)) {
					continue;
				}
				double each = across ? shape.length * rng.r(0.62, 0.95) : shape.width * rng.r(1.0, 1.25);
				int parts = std::max(2, (int)std::lround(size / each));
				double at = ((double)(parts / 2) / parts - 0.5) * size;
				Pt run = across ? box.across : box.along, step = across ? box.along : box.across;
				for (int attempt = 0; attempt < 9 && !split; attempt++) {
					double shift = attempt == 0 ? rng.r(-0.04, 0.04) * (grid ? 0.0 : 1.0) * size : rng.r(-0.26, 0.26) * size;
					double turn_by = grid ? 0.0 : rng.r(-0.14, 0.14);
					Pt way = unit(run + right_of(run) * turn_by);
					double bow = grid ? 0.0 : (district == SUBURB || district == VILLAGE ? rng.r(-1.0, 1.0) : rng.r(-1.0, 1.0)) * shape.bow;
					Pt through = box.mid + step * (at + shift) + run * (attempt < 3 ? 0.0 : rng.r(-0.2, 0.2) * (across ? box.w : box.l));
					int rank = area > (district == INDUSTRY ? 180000.0 : 90000.0) ? 2 : (in.type == 1 ? 4 : 3);
					split = divide(f, o, through, way, shape, bow, grid ? 34.0 : 24.0, rank, made);
				}
			}
			if (split) {
				lanes_left--;
				todo.push_back(made);
				todo.push_back(f);
			} else if (district == SUBURB || district == VILLAGE) {
				cul_de_sac(f, o, box, shape);
			}
		}
		// On hilly or wet ground there may be no block left for a stadium: then it takes the place of a park.
		for (Wish &w : wishes) {
			if (w.use != STADIUM) {
				continue;
			}
			// A full one if any park is big enough, a small ground otherwise.
			for (size_t k = 0; k < wishes.size() * 2 && w.face < 0; k++) {
				Wish &p = wishes[k % wishes.size()];
				bool small = k >= wishes.size();
				double least_w = small ? SMALL_GROUND_W : w.least_w, least_d = small ? SMALL_GROUND_D : w.least_d;
				if (p.use != PARK || p.face < 0) {
					continue;
				}
				std::vector<Corner> o = outline_of(map, p.face);
				double least = 1e18;
				Box box;
				for (int k = 0; k < 12; k++) {
					Box b = box_at(o, PI * 0.5 * k / 12.0);
					if (b.l * b.w < least) {
						least = b.l * b.w;
						box = b;
					}
				}
				if (box.l >= std::max(least_w, least_d) + 26.0 && box.w >= std::min(least_w, least_d) + 26.0) {
					w.least_w = least_w;
					w.least_d = least_d;
					w.face = p.face;
					map.faces[p.face].wish = (int)(&w - &wishes[0]);
					p.face = -1;
				}
			}
		}
	}

	// A short street with houses round its end, into a deep block.
	void cul_de_sac(int f, const std::vector<Corner> &o, const Box &box, const Shape &shape) {
		if (box.w < shape.width * 1.25 || box.l < 105.0 || rng.odds(0.25)) {
			return;
		}
		for (int attempt = 0; attempt < 5; attempt++) {
			double sign = rng.odds(0.5) ? 1.0 : -1.0;
			Pt start = box.mid + box.along * (rng.r(-0.2, 0.2) * box.l), way = box.across * sign;
			double best = 1e18;
			size_t at = 0;
			for (size_t i = 0; i < o.size(); i++) {
				Pt a = o[i].p, d = o[(i + 1) % o.size()].p - a;
				double k = cross(way, d);
				if (std::fabs(k) < 1e-9) {
					continue;
				}
				double t = cross(a - start, d) / k, u = cross(a - start, way) / k;
				if (u >= 0.0 && u <= 1.0 && t > 0.0 && t < best) {
					best = t;
					at = i;
				}
			}
			Hit hit;
			if (best > 1e17 || !settle_hit(o, at, start + way * best, way * -1.0, 0.0, hit) || hit.edge_of_town) {
				continue;
			}
			double l = std::min(box.w * 0.62, 95.0);
			Pt side = right_of(hit.inward);
			double bow = rng.r(-0.16, 0.16) * l;
			std::vector<Pt> p;
			int steps = std::max(3, (int)std::ceil(l / 9.0));
			for (int k = 0; k <= steps; k++) {
				double t = (double)k / steps;
				p.push_back(hit.p + hit.inward * (l * t) + side * (bow * t * t));
			}
			// Its end needs room for a turning place and the houses round it.
			bool room = passable(p, 0.1);
			for (size_t k = 0; k < p.size() && room; k++) {
				double want = std::min(30.0, l * k / steps * 0.62);
				for (size_t i = 0; i < o.size() && room; i++) {
					room = segment_distance2(p[k], o[i].p, o[(i + 1) % o.size()].p) >= want * want;
				}
				room = room && (k == 0 || inside(o, p[k]));
			}
			if (!room) {
				continue;
			}
			int v = place(hit, nullptr);
			map.add_spur(f, v, p, 4, names++);
			return;
		}
	}

	void make_wishes();
	Section section_of(const Edge &e, int district, double out_share, uint64_t salt) const;
	void finish_streets();
	void set_levels();
	void make_lots();
	void make_ground();
	Plan run();

	// The street or the piece of a road that each edge became.
	struct Made {
		int street = -1, arm = -1, piece = -1;
		Section sec;
		int district = OPEN;
	};
	std::vector<Made> made_of;
	std::vector<int> node_of; // vertex -> junction
	struct Placed {
		Pt mid, along, out; // out points away from the street
		double w, d;
	};
	struct Bound {
		Pt a, b;
		double keep;
		int half;
	};
	struct Site {
		int face;
		std::vector<Corner> outline;
		std::vector<Bound> bounds;
		std::vector<Placed> placed;
		int district;
		double share;
		bool steep = false;
		Box box;
	};
	bool fits(const Site &site, const Placed &q, int own) const;
	bool place_lot(Site &site, int half, double s, double w, double d, double gap, Placed &q) const;
	Lot lot_from(const Site &site, int half, double s, const Placed &q, int use, int index);
	bool grant(Site &site, Wish &w, int index, int step);
	void unevenness(const Placed &q, double &climb, double &rest) const;
	void fill(Site &site, int index);
	void add_stops();
};

// ---------------------------------------------------------------------------
// What a place of each size has
// ---------------------------------------------------------------------------

inline unsigned bit(int d) { return 1u << d; }

void Planner::make_wishes() {
	const unsigned MIDDLE = bit(CITY_CENTRE) | bit(OLD) | bit(TOWN_CENTRE), LIVING = bit(FLATS) | bit(SUBURB), WORKS = bit(INDUSTRY);
	auto add = [&](int use, double w, double d, double lw, double ld, unsigned where, double from, double to, int rank, bool reserve, int times = 1) {
		for (int k = 0; k < times; k++) {
			Wish x;
			x.use = use;
			x.w = w;
			x.d = d;
			x.least_w = lw;
			x.least_d = ld;
			x.districts = where;
			x.from = from;
			x.to = to;
			x.most_rank = rank;
			x.reserve = reserve;
			wishes.push_back(x);
		}
	};
	if (in.type == 3) {
		add(PARK, 170, 130, 90, 70, bit(FLATS) | MIDDLE, 0.15, 0.6, 4, true);
		add(STADIUM, 170, 140, 130, 110, LIVING | WORKS, 0.45, 1.0, 3, true);
		add(HOSPITAL, 120, 90, 80, 60, LIVING, 0.3, 0.9, 3, true);
		add(STATION, 110, 60, 75, 45, bit(FLATS) | MIDDLE | WORKS, 0.22, 0.75, 3, true);
		add(DEPOT, 100, 86, 78, 74, WORKS, 0.5, 1.1, 3, true, 4);
		add(BUS_DEPOT, 90, 74, 64, 56, WORKS | LIVING, 0.3, 1.1, 3, true);
		add(PARK, 150, 110, 80, 60, LIVING, 0.4, 1.0, 4, true, 2);
		add(SCHOOL, 90, 70, 60, 50, LIVING, 0.3, 1.0, 4, true, 3);
		add(SQUARE, 70, 50, 34, 28, MIDDLE, 0.0, 0.4, 3, true, 2);
		add(CHURCH, 46, 40, 30, 30, MIDDLE | LIVING, 0.0, 0.8, 4, false, 3);
		add(HALL, 46, 34, 30, 24, MIDDLE, 0.0, 0.4, 3, false);
		add(HOTEL, 34, 26, 26, 20, MIDDLE, 0.0, 0.45, 3, false, 2);
		add(CAR_PARK, 62, 40, 46, 34, MIDDLE | bit(FLATS), 0.05, 0.6, 3, false, 4);
		add(FUEL, 40, 30, 34, 26, LIVING | WORKS, 0.3, 1.2, 2, false, 5);
		add(CAFE, 14, 14, 10, 12, MIDDLE | LIVING, 0.0, 0.8, 3, false, 4);
	} else if (in.type == 2) {
		add(SQUARE, 56, 40, 30, 26, MIDDLE, 0.0, 0.4, 3, true);
		add(STATION, 80, 46, 56, 36, LIVING | WORKS | MIDDLE, 0.3, 0.95, 3, true);
		add(DEPOT, 92, 80, 74, 70, WORKS | LIVING, 0.45, 1.1, 3, true, 2);
		add(PARK, 110, 80, 60, 50, LIVING | MIDDLE, 0.25, 1.0, 4, true);
		add(SCHOOL, 80, 60, 56, 46, LIVING, 0.3, 1.0, 4, true);
		if (in.radius > 460.0) {
			add(HOSPITAL, 90, 70, 66, 52, LIVING, 0.4, 1.0, 3, true);
			add(BUS_DEPOT, 76, 60, 60, 52, WORKS | LIVING, 0.4, 1.1, 3, true);
		}
		add(CHURCH, 44, 38, 28, 28, MIDDLE | LIVING, 0.0, 0.7, 4, false);
		add(HALL, 38, 28, 26, 22, MIDDLE, 0.0, 0.5, 3, false);
		add(HOTEL, 30, 24, 22, 18, MIDDLE, 0.0, 0.5, 3, false);
		add(CAR_PARK, 52, 38, 40, 32, MIDDLE | LIVING, 0.1, 0.7, 3, false);
		add(FUEL, 40, 30, 34, 26, LIVING | WORKS | MIDDLE, 0.3, 1.3, 0, false, rng.odds(0.5) ? 2 : 1);
		add(CAFE, 14, 14, 10, 12, MIDDLE, 0.0, 0.6, 3, false, 2);
	} else {
		const unsigned V = bit(VILLAGE);
		if (rng.odds(0.75)) {
			add(PARK, 50, 40, 26, 24, V, 0.0, 0.6, 4, false); // the green
		}
		if (in.radius > 150.0 && rng.odds(0.75)) {
			add(CHURCH, 40, 36, 26, 26, V, 0.0, 0.8, 4, false);
		}
		if (rng.odds(0.85)) {
			add(CAFE, 16, 16, 12, 12, V, 0.0, 0.7, 3, false);
		}
		if (rng.odds(0.4)) {
			add(FUEL, 38, 28, 32, 25, V, 0.2, 1.3, 0, false);
		}
		if (in.radius > 190.0 && rng.odds(0.6)) {
			add(SCHOOL, 60, 46, 42, 36, V, 0.2, 1.0, 4, false);
		}
		add(BARN, 44, 40, 30, 28, V, 0.55, 1.3, 4, false, 2);
	}
}

Section Planner::section_of(const Edge &e, int district, double out_share, uint64_t salt) const {
	Section s;
	double pick = (double)(hash64(in.seed ^ (salt * 0x9e3779b97f4a7c15ULL)) >> 11) * (1.0 / 9007199254740992.0);
	if (in.type == 1) {
		s.lane = e.rank == 0 ? 3.0 : 2.5;
		s.pave = e.rank == 0 ? 1.7 : (pick < 0.5 ? 1.3 : 0.0);
		s.limit = e.rank == 0 ? 50.0 : 30.0;
		return s;
	}
	if (e.rank == 0) {
		s.lane = 3.25;
		s.park = 2.2;
		s.pave = 3.0;
		if (in.type == 3) {
			bool narrow = district == OLD || out_share < 0.16;
			if (!narrow) {
				s.lanes = 2;
				s.pave = 3.2;
				s.park = out_share < 0.62 && pick < 0.6 ? 2.2 : 0.0;
				s.median = (e.arm >= 0 && (hash64(in.seed + 77 + (uint64_t)e.arm) & 3) < 2) ? 3.2 : 0.0;
			}
			s.limit = out_share > 0.75 ? 60.0 : 50.0;
		} else {
			s.park = out_share < 0.7 ? 2.2 : 0.0;
		}
		return s;
	}
	if (e.rank == 1) {
		s.lane = 3.25;
		if (in.type == 3 && out_share > 0.42) {
			s.lanes = 2;
			s.median = 2.0;
			s.pave = 2.6;
			s.limit = 70.0;
		} else {
			s.park = in.type == 3 ? 2.2 : 0.0;
			s.pave = 2.6;
		}
		return s;
	}
	if (e.rank == 2) {
		s.lane = district == INDUSTRY ? 3.5 : 3.1;
		s.park = district == INDUSTRY ? 0.0 : 2.1;
		s.pave = 2.4;
		return s;
	}
	switch (district) {
		case OLD:
			s.lane = 2.6;
			s.pave = 1.7;
			s.limit = 30.0;
			break;
		case CITY_CENTRE:
			s.lane = 2.9;
			s.park = 2.1;
			s.pave = 2.8;
			break;
		case TOWN_CENTRE:
			s.lane = 2.8;
			s.park = pick < 0.55 ? 2.1 : 0.0;
			s.pave = 2.1;
			s.limit = 30.0;
			break;
		case FLATS:
			s.lane = 2.9;
			s.park = 2.1;
			s.pave = 2.4;
			break;
		case INDUSTRY:
			s.lane = 3.5;
			s.pave = 1.7;
			break;
		default:
			s.lane = 2.7;
			s.park = pick < 0.35 ? 2.0 : 0.0;
			s.pave = 1.9;
			s.limit = 30.0;
	}
	return s;
}

// ---------------------------------------------------------------------------
// Streets and junctions out of the map
// ---------------------------------------------------------------------------

void Planner::finish_streets() {
	size_t ne = map.edges.size();
	made_of.assign(ne, Made());
	node_of.assign(map.verts.size(), -1);
	auto node_for = [&](int v) {
		if (node_of[v] < 0) {
			node_of[v] = (int)out.nodes.size();
			Junction j;
			j.x = map.verts[v].p.x;
			j.z = map.verts[v].p.z;
			j.dead_end = map.verts[v].dead_end;
			out.nodes.push_back(j);
		}
		return node_of[v];
	};
	node_for(middle_vert);
	// Pieces of the roads from outside, sorted outwards. The last stretch, beyond the last
	// junction, stays part of the open road.
	out.pieces.resize(in.arms.size());
	for (size_t k = 0; k < in.arms.size(); k++) {
		std::vector<int> list;
		for (size_t e = 0; e < ne; e++) {
			if (map.edges[e].arm == (int)k && map.edges[e].road) {
				list.push_back((int)e);
			}
		}
		auto inner = [&](int e) { return map.edges[e].out ? map.edges[e].s0 : map.edges[e].s0 - map.edges[e].length; };
		std::sort(list.begin(), list.end(), [&](int p, int q) { return inner(p) < inner(q); });
		for (size_t i = 0; i < list.size(); i++) {
			const Edge &e = map.edges[list[i]];
			int near = e.out ? map.halves[2 * list[i]].from : map.halves[2 * list[i] + 1].from;
			int far = e.out ? map.halves[2 * list[i] + 1].from : map.halves[2 * list[i]].from;
			Made &m = made_of[list[i]];
			m.arm = (int)k;
			Pt mid = point_on(e.p, e.length * 0.5);
			m.district = district_at(mid);
			if (map.roads_from(far) < 2) {
				m.sec = Section();
				m.sec.lane = in.arms[k].cls == 0 ? 4.0 : 3.1;
				m.sec.pave = 1.4; // room beside the open road
				continue;
			}
			m.piece = (int)i;
			m.sec = section_of(e, m.district, share_out(mid), 9000 + k);
			Piece p;
			p.s0 = inner(list[i]);
			p.s1 = p.s0 + e.length;
			p.a = node_for(near);
			p.b = node_for(far);
			p.sec = m.sec;
			p.district = m.district;
			out.pieces[k].push_back(p);
			ArmRef r;
			r.arm = (int)k;
			r.piece = (int)i;
			r.half = m.sec.half() + m.sec.park;
			r.wide = m.sec.wide();
			Pt w0 = map.way_out(e.out ? 2 * list[i] : 2 * list[i] + 1), w1 = map.way_out(e.out ? 2 * list[i] + 1 : 2 * list[i]);
			r.starts = true;
			r.angle = std::atan2(w0.z, w0.x);
			out.nodes[p.a].arms.push_back(r);
			r.starts = false;
			r.angle = std::atan2(w1.z, w1.x);
			out.nodes[p.b].arms.push_back(r);
		}
	}
	for (size_t e = 0; e < ne; e++) {
		Edge &g = map.edges[e];
		if (!g.road || g.arm >= 0) {
			continue;
		}
		Made &m = made_of[e];
		Pt mid = point_on(g.p, g.length * 0.5);
		m.district = district_at(mid);
		m.sec = section_of(g, m.district, share_out(mid), (uint64_t)g.name);
		open_bends(g.p, m.sec.wide() + 9.0);
		g.length = line_length(g.p);
		m.street = (int)out.streets.size();
		Street s;
		s.a = node_for(map.halves[2 * e].from);
		s.b = node_for(map.halves[2 * e + 1].from);
		s.sec = m.sec;
		s.rank = g.rank;
		s.district = m.district;
		s.name = g.name;
		// Even samples about six metres apart along a smooth curve through the points.
		int count = std::max(4, (int)std::lround(g.length / 6.0)) + 1;
		const std::vector<Pt> &p = g.p;
		std::vector<double> cum(p.size(), 0.0);
		for (size_t i = 1; i < p.size(); i++) {
			cum[i] = cum[i - 1] + len(p[i] - p[i - 1]);
		}
		size_t seg = 0;
		for (int i = 0; i < count; i++) {
			double at = cum.back() * i / (count - 1);
			while (seg + 2 < p.size() && cum[seg + 1] < at) {
				seg++;
			}
			double span = std::max(cum[seg + 1] - cum[seg], 1e-6), t = clamp01((at - cum[seg]) / span);
			Pt p1 = p[seg], p2 = p[seg + 1];
			auto slope = [&](size_t k) {
				size_t a = k > 0 ? k - 1 : 0, b = k + 1 < p.size() ? k + 1 : k;
				return (p[b] - p[a]) * (1.0 / std::max(cum[b] - cum[a], 1e-6));
			};
			Pt m1 = slope(seg) * span, m2 = slope(seg + 1) * span;
			double t2 = t * t, t3 = t2 * t;
			Pt q = p1 * (2 * t3 - 3 * t2 + 1) + m1 * (t3 - 2 * t2 + t) + p2 * (-2 * t3 + 3 * t2) + m2 * (t3 - t2);
			s.x.push_back(q.x);
			s.z.push_back(q.z);
		}
		ArmRef r;
		r.street = m.street;
		r.half = m.sec.half() + m.sec.park;
		r.wide = m.sec.wide();
		Pt w = map.way_out(2 * (int)e);
		r.starts = true;
		r.angle = std::atan2(w.z, w.x);
		out.nodes[s.a].arms.push_back(r);
		w = map.way_out(2 * (int)e + 1);
		r.starts = false;
		r.angle = std::atan2(w.z, w.x);
		out.nodes[s.b].arms.push_back(r);
		out.streets.push_back(s);
	}
	// The last junction of each road from outside also has the open road.
	for (size_t k = 0; k < in.arms.size(); k++) {
		const std::vector<Piece> &list = out.pieces[k];
		int node = list.empty() ? 0 : list.back().b;
		double s = list.empty() ? 0.0 : list.back().s1;
		const Arm &a = in.arms[k];
		size_t i = 0;
		while (i + 3 < a.s.size() && a.s[i] < s + 12.0) {
			i++;
		}
		ArmRef r;
		r.arm = (int)k;
		r.piece = -1;
		r.starts = true;
		r.angle = std::atan2(a.z[i] - out.nodes[node].z, a.x[i] - out.nodes[node].x);
		r.half = a.cls == 0 ? 4.2 : (a.cls == 1 ? 3.3 : 2.4);
		r.wide = r.half + 1.6;
		out.nodes[node].arms.push_back(r);
	}
	for (size_t i = 0; i < out.nodes.size(); i++) {
		Junction &j = out.nodes[i];
		j.district = district_at({ j.x, j.z });
		std::sort(j.arms.begin(), j.arms.end(), [](const ArmRef &a, const ArmRef &b) { return a.angle < b.angle; });
		auto rank = [&](const ArmRef &a) { return a.arm >= 0 ? 0 : out.streets[a.street].rank; };
		int main = 0, best = 9, second = 9;
		for (const ArmRef &a : j.arms) {
			int r = rank(a);
			main += r <= 1;
			if (r < best) {
				second = best;
				best = r;
			} else {
				second = std::min(second, r);
			}
		}
		size_t n = j.arms.size();
		uint64_t salt = hash64(in.seed ^ (uint64_t)(i * 7919 + 17));
		bool round = false;
		if (n >= 3 && in.type >= 2) {
			if (i == 0 && n >= 5) {
				round = true;
			} else if (main >= 3 && in.type == 3) {
				round = share_out({ j.x, j.z }) > 0.4 ? (salt % 100) < 55 : (salt % 100) < 20;
			} else if (main >= 3) {
				round = (salt % 100) < 40;
			} else if (best <= 1 && second <= 2 && share_out({ j.x, j.z }) > 0.55) {
				round = (salt % 100) < 14;
			}
		} else if (n >= 5) {
			round = true;
		}
		shape_junction(j, j.district == INDUSTRY ? 9.0 : (j.district == OLD || in.type == 1 ? 4.0 : 6.0));
		if (round) {
			double half = 0.0;
			int lanes = 1;
			for (const ArmRef &a : j.arms) {
				half = std::max(half, a.half);
				lanes = std::max(lanes, a.arm >= 0 && a.piece >= 0 ? out.pieces[a.arm][a.piece].sec.lanes : (a.street >= 0 ? out.streets[a.street].sec.lanes : 1));
			}
			// Room for each street to meet the ring.
			double least = 1e9;
			for (size_t k = 0; k < n; k++) {
				double turn = j.arms[(k + 1) % n].angle - j.arms[k].angle;
				least = std::min(least, turn <= 0.0 ? turn + 2.0 * PI : turn);
			}
			double outer = std::max(lanes > 1 ? 24.0 : 17.0, (half * 2.0 + 4.0) / std::max(least, 0.5));
			// And from the next junction.
			bool room = outer < 40.0;
			for (size_t k = 0; k < out.nodes.size() && room; k++) {
				const Junction &o = out.nodes[k];
				const double far = std::hypot(o.x - j.x, o.z - j.z);
				room = k == i || far > outer + 16.0 + (k < i ? o.radius : (o.arms.size() < 3 ? 9.0 : 20.0));
			}
			if (room) {
				j.control = ROUNDABOUT;
				j.ring = outer - 3.6;
				j.radius = outer + 5.0;
			}
		}
		if (j.control != ROUNDABOUT) {
			if (in.type == 1 || n < 3) {
				j.control = best < second && n >= 3 ? PRIORITY : GIVE_WAY;
			} else if (main >= 3 || (main >= 2 && second <= 2 && n >= 4 && best <= 1) || (best <= 2 && second <= 2 && n >= 4)) {
				j.control = SIGNALS;
			} else if (best <= 1 && second <= 1 && (salt % 100) < 30 && share_out({ j.x, j.z }) < 0.6) {
				j.control = SIGNALS;
			} else {
				j.control = best <= 2 ? PRIORITY : GIVE_WAY;
			}
		}
		if (j.dead_end) {
			j.radius = in.type == 1 ? 7.5 : 9.0;
		}
	}
}

void Planner::set_levels() {
	auto arm_y = [&](const Arm &a, double s) {
		size_t i = 1;
		while (i + 1 < a.s.size() && a.s[i] < s) {
			i++;
		}
		return lerp((double)a.y[i - 1], (double)a.y[i], clamp01((s - a.s[i - 1]) / std::max(a.s[i] - a.s[i - 1], 1e-6)));
	};
	std::vector<uint8_t> held(out.nodes.size(), 0); // on a road from outside, whose level is given
	held[0] = 1;
	for (size_t i = 0; i < out.nodes.size(); i++) {
		Junction &j = out.nodes[i];
		if (i == 0) {
			j.y = in.y;
			continue;
		}
		j.y = level(j.x, j.z);
		double gx = (level(j.x + 14.0, j.z) - level(j.x - 14.0, j.z)) / 28.0, gz = (level(j.x, j.z + 14.0) - level(j.x, j.z - 14.0)) / 28.0;
		double l = std::hypot(gx, gz), most = j.control == ROUNDABOUT ? 0.02 : 0.045;
		if (l > most) {
			gx *= most / l;
			gz *= most / l;
		}
		for (const ArmRef &a : j.arms) {
			if (a.arm < 0) {
				continue;
			}
			const std::vector<Piece> &list = out.pieces[a.arm];
			double s = a.piece < 0 ? list.back().s1 : (a.starts ? list[a.piece].s0 : list[a.piece].s1);
			const Arm &road = in.arms[a.arm];
			j.y = arm_y(road, s);
			held[i] = 1;
			double along = std::clamp((arm_y(road, s + 16.0) - arm_y(road, s - 16.0)) / 32.0, -most, most);
			Pt t{ std::cos(a.angle), std::sin(a.angle) };
			if (!a.starts) {
				t = t * -1.0; // outwards along the road, whichever side of the junction this piece is on
			}
			Pt side = right_of(t);
			double across = std::clamp(gx * side.x + gz * side.z, -0.025, 0.025);
			gx = t.x * along + side.x * across;
			gz = t.z * along + side.z * across;
			break;
		}
		j.gx = gx;
		j.gz = gz;
	}
	// Junctions are raised and lowered until the streets between them are gentle enough.
	std::vector<double> free_run;
	for (const Street &s : out.streets) {
		double l = 0.0;
		for (size_t i = 1; i < s.x.size(); i++) {
			l += std::hypot(s.x[i] - s.x[i - 1], s.z[i] - s.z[i - 1]);
		}
		free_run.push_back(std::max(l - out.nodes[s.a].radius - out.nodes[s.b].radius - 10.0, l * 0.3));
	}
	for (int pass = 0; pass < 160; pass++) {
		double worst = 0.0;
		for (size_t k = 0; k < out.streets.size(); k++) {
			const Street &s = out.streets[k];
			Junction &a = out.nodes[s.a], &b = out.nodes[s.b];
			double fa = held[s.a] ? 0.0 : 1.0, fb = held[s.b] ? 0.0 : 1.0, d = b.y - a.y, most = free_run[k] * 0.075;
			double over = std::fabs(d) - most;
			if (over <= 0.0 || fa + fb == 0.0) {
				continue;
			}
			worst = std::max(worst, over);
			double move = (d > 0.0 ? over : -over) / (fa + fb);
			a.y += move * fa;
			b.y -= move * fb;
		}
		if (worst < 0.05) {
			break;
		}
	}
	for (Street &s : out.streets) {
		size_t n = s.x.size();
		std::vector<double> at(n, 0.0), y(n), t(n);
		for (size_t i = 0; i < n; i++) {
			if (i > 0) {
				at[i] = at[i - 1] + std::hypot(s.x[i] - s.x[i - 1], s.z[i] - s.z[i - 1]);
			}
			y[i] = level(s.x[i], s.z[i]);
		}
		const Junction &a = out.nodes[s.a], &b = out.nodes[s.b];
		double l = at.back(), ra = std::min(a.radius + 2.0, l * 0.35), rb = std::min(b.radius + 2.0, l * 0.35);
		// A roundabout is level out to its rim, however short the street is that leaves it.
		const double left = (l - rb) * 0.68, right = (l - ra) * 0.68;
		if (a.ring > 0.0) {
			ra = std::max(ra, std::min(a.radius + 2.0, left));
		}
		if (b.ring > 0.0) {
			rb = std::max(rb, std::min(b.radius + 2.0, right));
		}
		auto plane = [&](const Junction &j, size_t i) { return j.y + j.gx * (s.x[i] - j.x) + j.gz * (s.z[i] - j.z); };
		size_t ia = 0, ib = n - 1; // the last sample on each junction
		while (ia + 1 < n && at[ia + 1] <= ra) {
			ia++;
		}
		while (ib > ia + 1 && l - at[ib - 1] <= rb) {
			ib--;
		}
		double ya = plane(a, ia), yb = plane(b, ib);
		double steepest = std::max(0.085, std::fabs(yb - ya) / std::max(at[ib] - at[ia], 1.0) * 1.12);
		// The natural line, held to a slope: half way between the two envelopes of that slope.
		std::vector<double> up = y, down = y;
		for (size_t i = 1; i < n; i++) {
			double step = steepest * (at[i] - at[i - 1]);
			up[i] = std::min(up[i], up[i - 1] + step);
			down[i] = std::max(down[i], down[i - 1] - step);
		}
		for (size_t i = n - 1; i-- > 0;) {
			double step = steepest * (at[i + 1] - at[i]);
			up[i] = std::min(up[i], up[i + 1] + step);
			down[i] = std::max(down[i], down[i + 1] - step);
		}
		for (size_t i = 0; i < n; i++) {
			if (i <= ia) {
				y[i] = plane(a, i);
			} else if (i >= ib) {
				y[i] = plane(b, i);
			} else {
				double da = steepest * (at[i] - at[ia]), db = steepest * (at[ib] - at[i]);
				y[i] = std::clamp((up[i] + down[i]) * 0.5, std::max(ya - da, yb - db), std::min(ya + da, yb + db));
			}
		}
		for (int pass = 0; pass < 8; pass++) {
			t = y;
			for (size_t i = ia + 1; i < ib; i++) {
				y[i] = t[i] * 0.5 + (t[i - 1] + t[i + 1]) * 0.25;
			}
		}
		// It leaves the even plane of each junction gradually, or a wheel would feel a corner there.
		ease_profile(y, at, ia, ib);
		s.y.resize(n);
		s.bank.resize(n);
		for (size_t i = 0; i < n; i++) {
			// Across: from the lie of one junction to that of the other, and level far from both.
			const double over = smoothstep(ra, std::max(l - rb, ra + 1.0), at[i]), firm = 1.0 - smoothstep(0.0, 70.0, std::min(at[i] - ra, l - rb - at[i]));
			size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : i;
			Pt side = right_of(unit({ s.x[i1] - s.x[i0], s.z[i1] - s.z[i0] }));
			s.y[i] = (float)y[i];
			s.bank[i] = (float)(lerp(a.gx * side.x + a.gz * side.z, b.gx * side.x + b.gz * side.z, over) * firm);
		}
	}
}

// ---------------------------------------------------------------------------
// Lots
// ---------------------------------------------------------------------------

bool overlap(Pt ma, Pt ua, double wa, double da, Pt mb, Pt ub, double wb, double db) {
	Pt va = right_of(ua), vb = right_of(ub), m = mb - ma;
	for (Pt axis : { ua, va, ub, vb }) {
		double ra = std::fabs(dot(axis, ua)) * wa * 0.5 + std::fabs(dot(axis, va)) * da * 0.5;
		double rb = std::fabs(dot(axis, ub)) * wb * 0.5 + std::fabs(dot(axis, vb)) * db * 0.5;
		if (std::fabs(dot(m, axis)) > ra + rb - 0.15) {
			return false;
		}
	}
	return true;
}

bool Planner::fits(const Site &site, const Placed &q, int own) const {
	for (const Placed &p : site.placed) {
		if (overlap(p.mid, p.along, p.w, p.d, q.mid, q.along, q.w, q.d)) {
			return false;
		}
	}
	Pt corners[4];
	int k = 0;
	for (double u : { -0.5, 0.5 }) {
		for (double v : { -0.5, 0.5 }) {
			corners[k++] = q.mid + q.along * (q.w * u) + q.out * (q.d * v);
		}
	}
	for (Pt p : corners) {
		if (!inside(site.outline, p) || is_bad(p)) {
			return false;
		}
	}
	// No street may touch the lot: the nearest a line comes to a box.
	for (const Bound &b : site.bounds) {
		Pt ra = b.a - q.mid, rb = b.b - q.mid;
		double ua = dot(ra, q.along), ub = dot(rb, q.along), va = dot(ra, q.out), vb = dot(rb, q.out);
		double hw = q.w * 0.5 + b.keep, hd = q.d * 0.5 + b.keep;
		if ((ua > hw && ub > hw) || (ua < -hw && ub < -hw) || (va > hd && vb > hd) || (va < -hd && vb < -hd)) {
			continue;
		}
		double keep2 = (b.keep - (b.half == own ? 0.12 : 0.0));
		keep2 *= keep2;
		for (Pt p : corners) {
			if (segment_distance2(p, b.a, b.b) < keep2) {
				return false;
			}
		}
		// The ends and the middle of the line against the box.
		for (double t : { 0.0, 0.5, 1.0 }) {
			double u = std::fabs(lerp(ua, ub, t)) - q.w * 0.5, v = std::fabs(lerp(va, vb, t)) - q.d * 0.5;
			double du = std::max(u, 0.0), dv = std::max(v, 0.0);
			if (du * du + dv * dv < keep2) {
				return false;
			}
		}
	}
	return true;
}

// A box of ground along one side of a block, from s metres along it. gap: from the pavement.
bool Planner::place_lot(Site &site, int half, double s, double w, double d, double gap, Placed &q) const {
	const Edge &e = map.edges[half / 2];
	double off = made_of[half / 2].sec.wide() + gap;
	bool back = half & 1;
	Pt ta, tb;
	Pt a = point_on(e.p, back ? e.length - s : s, &ta), b = point_on(e.p, back ? e.length - s - w : s + w, &tb);
	if (back) {
		ta = ta * -1.0;
		tb = tb * -1.0;
	}
	Pt along = unit(b - a), in_way = right_of(along); // the block lies to the right
	// On the outside of a bend the middle of the front would stand in the street.
	double most = 0.0;
	for (double t : { 0.25, 0.5, 0.75 }) {
		Pt m = point_on(e.p, back ? e.length - s - w * t : s + w * t);
		most = std::max(most, dot(m - a, in_way));
	}
	if (most > 5.0) {
		return false;
	}
	q.along = along;
	q.out = in_way;
	q.w = w;
	q.d = d;
	q.mid = (a + b) * 0.5 + in_way * (off + most + d * 0.5);
	return fits(site, q, half);
}

Lot Planner::lot_from(const Site &site, int half, double s, const Placed &q, int use, int index) {
	Lot l;
	const Made &m = made_of[half / 2];
	const Edge &e = map.edges[half / 2];
	l.x = q.mid.x;
	l.z = q.mid.z;
	l.w = q.w;
	l.d = q.d;
	Pt face = q.out * -1.0;
	l.yaw = std::atan2(face.x, face.z); // turns +z to face the street
	l.use = use;
	l.seed = (uint32_t)rng.next();
	l.street = m.street;
	l.arm = m.arm;
	l.piece = m.piece;
	bool back = half & 1;
	double mid = back ? e.length - s - q.w * 0.5 : s + q.w * 0.5;
	int side = back ? -1 : 1;
	if (m.arm >= 0) {
		double inner = e.out ? e.s0 : e.s0 - e.length;
		l.along = e.out ? mid : e.length - mid;
		if (m.piece < 0) {
			l.along += inner; // measured from the middle on the open road
		}
		side = e.out ? side : -side;
	} else {
		l.along = mid;
	}
	l.side = side;
	l.block = index;
	l.district = site.district;
	return l;
}

// Places that cars, buses or lorries drive onto.
static bool driven_onto(int use) {
	return use == HOSPITAL || use == STATION || use == CAR_PARK || use == FUEL || use == BUS_DEPOT || use == DEPOT || use == SERVICES;
}

// How uneven a lot is: how much the street climbs along its front, and how far the rest of it lies off the street.
void Planner::unevenness(const Placed &q, double &climb, double &rest) const {
	double lo = 1e9, hi = -1e9, front = 0.0;
	for (double u : { -0.45, 0.0, 0.45 }) {
		Pt p = q.mid - q.out * (q.d * 0.5 + 4.0) + q.along * (u * q.w);
		double h = level(p.x, p.z);
		lo = std::min(lo, h);
		hi = std::max(hi, h);
		front += h / 3.0;
	}
	climb = hi - lo;
	rest = 0.0;
	for (double u : { -0.5, 0.0, 0.5 }) {
		for (double v : { 0.0, 0.5 }) {
			Pt p = q.mid + q.out * (v * q.d) + q.along * (u * q.w);
			rest = std::max(rest, std::fabs(level(p.x, p.z) - front));
		}
	}
}

// step: how level the ground has to be, from 0 (very) to 3 (as good as anything).
bool Planner::grant(Site &site, Wish &w, int index, int step) {
	struct Try {
		int half;
		double score;
	};
	std::vector<Try> sides;
	for (int h : map.cycle(site.face)) {
		const Edge &e = map.edges[h / 2];
		if (!e.road || e.length < w.least_w + 8.0 || e.rank > std::max(w.most_rank, 0) || (w.most_rank == 0 && e.arm < 0)) {
			continue;
		}
		sides.push_back({ h, e.rank * 100.0 - std::min(e.length, 200.0) });
	}
	std::sort(sides.begin(), sides.end(), [](const Try &a, const Try &b) { return a.score < b.score || (a.score == b.score && a.half < b.half); });
	static const double CLIMB[] = { 0.4, 0.7, 1.2, 1.8 }, REST[] = { 0.8, 1.6, 2.6, 3.4 };
	const bool level_only = driven_onto(w.use); // rather none than one behind a wall of earth
	for (double size : { 1.0, 0.86, 0.72, 0.6, 0.0 }) {
		double lw = std::max(w.least_w, w.w * size), ld = std::max(w.least_d, w.d * size);
		for (const Try &t : sides) {
			double length = map.edges[t.half / 2].length;
			for (int k = 0; k < 7; k++) {
				double s = (length - lw) * (0.5 + 0.07 * ((k + 1) / 2) * ((k & 1) ? 1.0 : -1.0) * 2.0);
				Placed q;
				if (s > 4.0 && s + lw < length - 4.0 && place_lot(site, t.half, s, lw, ld, 0.15, q)) {
					if (level_only) {
						double climb = 0.0, rest = 0.0;
						unevenness(q, climb, rest);
						if (climb > CLIMB[step] || rest > REST[step]) {
							continue;
						}
					}
					site.placed.push_back(q);
					Lot l = lot_from(site, t.half, s, q, w.use, index);
					l.kind = w.use;
					bool facility = w.use >= FUEL && w.use <= SERVICES;
					facility = facility || w.use == HOSPITAL || w.use == STATION || w.use == CAR_PARK;
					if (facility) {
						out.facilities.push_back(l);
					} else {
						l.kind = -1;
						out.lots.push_back(l);
					}
					w.met = true;
					return true;
				}
			}
		}
	}
	return false;
}

// Ordinary buildings all along the streets round a block.
void Planner::fill(Site &site, int index) {
	std::vector<int> sides;
	for (int h : map.cycle(site.face)) {
		if (map.edges[h / 2].road) {
			sides.push_back(h);
		}
	}
	std::sort(sides.begin(), sides.end(), [&](int a, int b) {
		const Edge &p = map.edges[a / 2], &q = map.edges[b / 2];
		return p.rank != q.rank ? p.rank < q.rank : (p.length != q.length ? p.length > q.length : a < b);
	});
	int d = site.district;
	double deepest = std::max(site.box.w * 0.5 - 2.0, 14.0);
	for (int h : sides) {
		const Edge &e = map.edges[h / 2];
		const Section &sec = made_of[h / 2].sec;
		bool main = e.rank <= 1, open_road = made_of[h / 2].arm >= 0 && made_of[h / 2].piece < 0;
		double s = 8.0;
		// One kind of housing runs along a side of a block.
		double kind = rng.u(), central = clamp01(1.0 - site.share * (in.type == 3 ? 2.2 : 1.8));
		double same_w = rng.r(6.2, 7.8);
		int guard = 0;
		while (s < e.length - 12.0 && guard++ < 400) {
			int use = HOUSE;
			double w = 16.0, deep = 28.0, gap = 0.15, after = 0.0;
			double pick = rng.u();
			switch (d) {
				case VILLAGE:
					w = rng.r(15.0, 24.0);
					deep = rng.r(24.0, 34.0);
					after = rng.odds(0.25) ? rng.r(4.0, 22.0) : 0.5;
					if (main && site.share < 0.35 && pick < 0.16) {
						use = SHOP;
						w = rng.r(10.0, 14.0);
						deep = 18.0;
					} else if (kind < 0.22 && site.share < 0.6) {
						use = TERRACE;
						w = same_w;
						deep = 24.0;
						after = rng.odds(0.12) ? 6.0 : 0.0;
					}
					break;
				case TOWN_CENTRE:
					use = pick < (main ? 0.72 : 0.4) ? SHOP : (pick < 0.86 ? TERRACE : (pick < 0.94 ? OFFICE : APARTMENTS));
					w = use == TERRACE ? same_w : (use == SHOP ? rng.r(7.0, 13.0) : rng.r(14.0, 22.0));
					deep = use == TERRACE ? 20.0 : 17.0;
					after = rng.odds(0.12) ? 4.0 : 0.0;
					break;
				case CITY_CENTRE:
					if (pick < 0.12 + 0.35 * central) {
						use = TOWER;
						w = rng.r(28.0, 40.0);
						deep = rng.r(26.0, 34.0);
					} else if (pick < 0.6) {
						use = OFFICE;
						w = rng.r(17.0, 30.0);
						deep = rng.r(17.0, 24.0);
					} else if (pick < 0.86) {
						use = SHOP;
						w = rng.r(11.0, 20.0);
						deep = rng.r(15.0, 20.0);
					} else {
						use = APARTMENTS;
						w = rng.r(18.0, 28.0);
						deep = 18.0;
					}
					after = rng.odds(0.1) ? 5.0 : 0.0;
					break;
				case OLD:
					use = pick < (main ? 0.75 : 0.4) ? SHOP : (pick < 0.9 ? TERRACE : APARTMENTS);
					w = use == APARTMENTS ? rng.r(12.0, 18.0) : rng.r(6.5, 11.0);
					deep = 14.5;
					after = rng.odds(0.07) ? 3.5 : 0.0;
					break;
				case FLATS:
					if (kind < 0.62) {
						use = main && pick < 0.35 ? SHOP : APARTMENTS;
						w = use == SHOP ? rng.r(12.0, 20.0) : rng.r(20.0, 34.0);
						deep = kind < 0.35 ? 17.0 : 26.0;
						after = kind < 0.35 ? (rng.odds(0.12) ? 5.0 : 0.0) : rng.r(6.0, 14.0);
					} else {
						use = main && pick < 0.3 ? SHOP : TERRACE;
						w = use == SHOP ? rng.r(9.0, 14.0) : same_w;
						deep = 24.0;
						after = rng.odds(0.07) ? 5.0 : 0.0;
					}
					break;
				case INDUSTRY:
					use = pick < 0.45 ? WAREHOUSE : (pick < 0.85 ? FACTORY : OFFICE);
					w = use == OFFICE ? rng.r(20.0, 30.0) : rng.r(36.0, 66.0);
					deep = use == OFFICE ? 26.0 : rng.r(38.0, 58.0);
					after = rng.r(2.0, 9.0);
					break;
				default:
					if (main && pick < 0.12) {
						use = SHOP;
						w = rng.r(11.0, 17.0);
						deep = 24.0;
					} else if (kind < 0.28) {
						use = TERRACE;
						w = same_w;
						deep = 27.0;
						after = rng.odds(0.14) ? 4.0 : 0.0;
					} else if (kind < 0.34 && !main) {
						use = APARTMENTS;
						w = rng.r(20.0, 28.0);
						deep = 28.0;
						after = 5.0;
					} else {
						w = kind < 0.6 ? rng.r(11.5, 13.5) : rng.r(14.0, 21.0);
						deep = kind < 0.6 ? 29.0 : 33.0;
						after = rng.odds(0.05) ? 6.0 : 0.3;
					}
			}
			if (open_road) {
				gap = 1.0;
				if (rng.odds(0.12)) {
					after += rng.r(8.0, 40.0);
				}
			}
			deep = std::min(deep, deepest);
			if (s + w > e.length - 6.0) {
				w = e.length - 6.0 - s;
				if (w < (use == HOUSE ? 11.0 : 6.0)) {
					break;
				}
			}
			Placed q;
			bool ok = place_lot(site, h, s, w, deep, gap, q);
			if (!ok && deep > 17.0) {
				ok = place_lot(site, h, s, w, deep * 0.68, gap, q);
			}
			if (!ok && w > 15.0 && d != INDUSTRY) {
				w = 12.0;
				ok = place_lot(site, h, s, w, std::min(deep, 16.0), gap, q);
				use = use == TOWER || use == OFFICE ? SHOP : use;
			}
			if (ok) {
				site.placed.push_back(q);
				out.lots.push_back(lot_from(site, h, s, q, use, index));
				s += w + after;
			} else {
				s += 3.0;
			}
		}
		(void)sec;
	}
}

void Planner::make_lots() {
	std::vector<Site> sites;
	for (size_t f = 1; f < map.faces.size(); f++) {
		Site s;
		s.face = (int)f;
		s.outline = outline_of(map, (int)f);
		double area = area_of(s.outline);
		if (area < 150.0) {
			continue;
		}
		double least = 1e18;
		for (int k = 0; k < 12; k++) {
			Box b = box_at(s.outline, PI * 0.5 * k / 12.0);
			if (b.l * b.w < least) {
				least = b.l * b.w;
				s.box = b;
			}
		}
		Pt mid = s.box.mid;
		s.district = district_at(mid);
		s.share = share_out(mid);
		int steep = 0, of = 0;
		for (int i = -3; i <= 3; i++) {
			for (int j = -2; j <= 2; j++) {
				Pt p = mid + s.box.along * (s.box.l * i * 0.14) + s.box.across * (s.box.w * j * 0.2);
				if (inside(s.outline, p)) {
					of++;
					steep += is_bad(p);
				}
			}
		}
		s.steep = of > 0 && steep * 2 > of;
		// Its sides with fewer points: straight runs need only their ends.
		for (int h : map.cycle((int)f)) {
			const Edge &e = map.edges[h / 2];
			if (!e.road) {
				continue;
			}
			const std::vector<Pt> &p = e.p;
			double keep = made_of[h / 2].sec.wide();
			size_t from = 0;
			for (size_t i = 1; i < p.size(); i++) {
				bool last = i + 1 == p.size();
				if (!last) {
					double off = std::fabs(cross(unit(p[i + 1] - p[from]), p[i] - p[from]));
					if (off < 0.25 && len(p[i + 1] - p[from]) < 45.0) {
						continue;
					}
				}
				s.bounds.push_back({ p[from], p[i], keep, h });
				from = i;
			}
		}
		// Junctions that are wider than their streets.
		for (int h : map.cycle((int)f)) {
			int v = map.halves[h].from, n = node_of[v];
			if (n < 0) {
				continue;
			}
			const Junction &j = out.nodes[n];
			if (j.control == ROUNDABOUT) {
				s.bounds.push_back({ map.verts[v].p, map.verts[v].p, j.radius + 1.0, -1 });
			} else if (j.dead_end) {
				s.bounds.push_back({ map.verts[v].p, map.verts[v].p, j.radius + 2.2, -1 });
			}
		}
		sites.push_back(s);
	}
	// First what the place must have, on the blocks kept back for it, then wherever it fits.
	for (size_t i = 0; i < sites.size(); i++) {
		int w = map.faces[sites[i].face].wish;
		if (w >= 0 && !sites[i].steep) {
			for (int step = driven_onto(wishes[w].use) ? 0 : 3; step < (driven_onto(wishes[w].use) ? 2 : 4) && !wishes[w].met; step++) {
				grant(sites[i], wishes[w], (int)i, step);
			}
		}
	}
	std::vector<int> order;
	for (size_t i = 0; i < sites.size(); i++) {
		order.push_back((int)i);
	}
	for (size_t k = order.size(); k > 1; k--) {
		std::swap(order[k - 1], order[(size_t)rng.below((int)k)]);
	}
	size_t from = 0;
	for (Wish &w : wishes) {
		for (int pass = 0; pass < (w.use == STADIUM ? 3 : 2) && !w.met; pass++) {
			if (pass == 2) { // a small ground, rather than none
				w.least_w = SMALL_GROUND_W;
				w.least_d = SMALL_GROUND_D;
			}
			// What one drives onto looks through all the blocks for level ground, then for ground a little less level.
			const size_t first = driven_onto(w.use) ? 0 : order.size() * 3;
			for (size_t k = first; k < order.size() * (first == 0 && pass == 0 ? 3 : 4) && !w.met; k++) {
				Site &s = sites[(size_t)order[(k + from) % order.size()]];
				if (s.steep || s.box.l < w.least_w + 14.0 || s.box.w < w.least_d + 8.0) {
					continue;
				}
				if (pass == 0 && (!(w.districts & bit(s.district)) || s.share < w.from || s.share > w.to || map.faces[s.face].wish >= 0)) {
					continue;
				}
				grant(s, w, order[(k + from) % order.size()], (int)(k / order.size()));
			}
		}
		from += 7;
	}
	for (size_t i = 0; i < sites.size(); i++) {
		Site &s = sites[i];
		bool park = map.faces[s.face].wish >= 0 && (wishes[map.faces[s.face].wish].use == PARK);
		if (!s.steep && !park) {
			fill(s, (int)i);
		}
		Block b;
		b.district = s.district;
		b.use = s.steep ? WOOD : (park ? PARK : GARDEN);
		b.seed = (uint32_t)rng.next();
		// Drawn in to the backs of the pavements.
		std::vector<Corner> &o = s.outline;
		size_t n = o.size();
		for (size_t k = 0; k < n; k++) {
			Pt before = unit(o[k].p - o[(k + n - 1) % n].p), after = unit(o[(k + 1) % n].p - o[k].p);
			int hb = o[(k + n - 1) % n].half, ha = o[k].half;
			double wb = map.edges[hb / 2].road ? made_of[hb / 2].sec.wide() : 0.0, wa = map.edges[ha / 2].road ? made_of[ha / 2].sec.wide() : 0.0;
			double turn = cross(before, after);
			if (std::fabs(turn) < 0.15) {
				b.outline.push_back(o[k].p + right_of(unit(before + after)) * std::max(wa, wb));
			} else {
				// Where the two inner lines cross.
				double u = (wa - wb * dot(before, after)) / -turn;
				Pt p = o[k].p + right_of(before) * wb - before * u;
				if (std::fabs(u) > 60.0 || turn < 0.0) {
					b.outline.push_back(o[k].p + right_of(before) * wb);
					p = o[k].p + right_of(after) * wa;
				}
				b.outline.push_back(p);
			}
		}
		out.blocks.push_back(b);
	}
}

// Bus stops in pairs along the main streets, and places for taxis to wait.
void Planner::add_stops() {
	std::vector<Pt> taken;
	double apart = in.type == 3 ? 330.0 : 300.0;
	auto kerbside = [&](int e, double s, int side, int use, double w) {
		const Edge &g = map.edges[e];
		const Made &m = made_of[e];
		Pt way;
		Pt p = point_on(g.p, s, &way);
		Pt off = right_of(way) * (double)side;
		Lot l;
		double at = m.sec.half() + m.sec.park;
		Pt q = p + off * (at + std::max(m.sec.pave, 1.4) * 0.5);
		l.x = q.x;
		l.z = q.z;
		l.w = w;
		l.d = std::max(m.sec.pave, 1.4);
		l.yaw = std::atan2(-off.x, -off.z);
		l.use = l.kind = use;
		l.seed = (uint32_t)rng.next();
		l.street = m.street;
		l.arm = m.arm;
		l.piece = m.piece;
		l.along = m.arm >= 0 && !g.out ? g.length - s : s;
		l.side = m.arm >= 0 && !g.out ? -side : side;
		if (m.arm >= 0 && m.piece < 0) {
			l.along += g.out ? g.s0 : g.s0 - g.length;
		}
		l.district = m.district;
		out.facilities.push_back(l);
	};
	// Well clear of every junction: some, like roundabouts, are far wider than their streets.
	auto clear = [&](const Edge &g, double s) {
		Pt p = point_on(g.p, s);
		for (const Junction &n : out.nodes) {
			if (len(Pt{ n.x, n.z } - p) < n.radius + 13.0) {
				return false;
			}
		}
		return true;
	};
	std::vector<int> edges;
	for (size_t e = 0; e < map.edges.size(); e++) {
		const Edge &g = map.edges[e];
		if (g.road && g.rank <= (in.type == 1 ? 0 : 2) && g.length > 84.0 && (g.arm < 0 || made_of[e].piece >= 0 || in.type == 1)) {
			edges.push_back((int)e);
		}
	}
	std::sort(edges.begin(), edges.end(), [&](int a, int b) {
		const Edge &p = map.edges[a], &q = map.edges[b];
		return p.rank != q.rank ? p.rank < q.rank : a < b;
	});
	int most = in.type == 1 ? 1 : 80, pairs = 0;
	for (int e : edges) {
		const Edge &g = map.edges[e];
		if (pairs >= most) {
			break;
		}
		Pt mid = point_on(g.p, g.length * 0.5);
		bool near = false;
		for (Pt t : taken) {
			near = near || len(t - mid) < apart;
		}
		if (near) {
			continue;
		}
		// The two are set a little apart, each beyond the other as its bus sees it.
		double gap = std::min(g.length * 0.5 - 34.0, 14.0);
		if (!clear(g, g.length * 0.5 + gap) || !clear(g, g.length * 0.5 - gap)) {
			gap = 0.0;
			if (!clear(g, g.length * 0.5)) {
				continue;
			}
		}
		taken.push_back(mid);
		pairs++;
		kerbside(e, g.length * 0.5 + gap, 1, BUS_STOP, 16.0);
		kerbside(e, g.length * 0.5 - gap, -1, BUS_STOP, 16.0);
	}
	if (in.type >= 2) {
		// By the station, and in the middle of the place.
		std::vector<Pt> near;
		for (const Lot &l : out.facilities) {
			if (l.kind == STATION) {
				near.push_back({ l.x, l.z });
			}
		}
		near.push_back(c);
		for (Pt want : near) {
			int best = -1;
			double least = 1e18;
			for (size_t e = 0; e < map.edges.size(); e++) {
				const Edge &g = map.edges[e];
				if (!g.road || made_of[e].sec.park < 1.9 || g.length < 58.0 || (g.arm >= 0 && made_of[e].piece < 0) || !clear(g, g.length * 0.5)) {
					continue;
				}
				double d = len(point_on(g.p, g.length * 0.5) - want);
				if (d < least) {
					least = d;
					best = (int)e;
				}
			}
			if (best >= 0) {
				const Edge &g = map.edges[best];
				Pt way, p = point_on(g.p, g.length * 0.5, &way);
				kerbside(best, g.length * 0.5, dot(right_of(way), want - p) >= 0.0 ? 1 : -1, TAXI_RANK, 18.0);
			}
		}
	}
}

// ---------------------------------------------------------------------------
// The ground
// ---------------------------------------------------------------------------

void Planner::make_ground() {
	Ground &g = out.ground;
	double far = 0.0;
	for (double r : rim) {
		far = std::max(far, r);
	}
	const double FADE = 70.0;
	double reach = far + FADE + g.step;
	g.x0 = c.x - reach;
	g.z0 = c.z - reach;
	g.w = g.h = (int)std::ceil(reach * 2.0 / g.step) + 2;
	g.y.resize((size_t)g.w * g.h);
	g.share.resize(g.y.size());
	std::vector<float> sum(g.y.size(), 0.0f), count(g.y.size(), 0.0f), fix(g.y.size(), 0.0f);
	for (const Street &s : out.streets) {
		for (size_t i = 0; i < s.x.size(); i++) {
			int a = (int)std::lround((s.x[i] - g.x0) / g.step), b = (int)std::lround((s.z[i] - g.z0) / g.step);
			if (a >= 0 && b >= 0 && a < g.w && b < g.h) {
				sum[(size_t)b * g.w + a] += (float)(s.y[i] - level(s.x[i], s.z[i]));
				count[(size_t)b * g.w + a] += 1.0f;
			}
		}
	}
	for (int pass = 0; pass < 24; pass++) {
		for (int j = 1; j + 1 < g.h; j++) {
			for (int i = 1; i + 1 < g.w; i++) {
				size_t k = (size_t)j * g.w + i;
				fix[k] = count[k] > 0.0f ? sum[k] / count[k] : (fix[k - 1] + fix[k + 1] + fix[k - g.w] + fix[k + g.w]) * 0.24f;
			}
		}
	}
	for (int j = 0; j < g.h; j++) {
		for (int i = 0; i < g.w; i++) {
			size_t k = (size_t)j * g.w + i;
			Pt p{ g.x0 + i * g.step, g.z0 + j * g.step }, d = p - c;
			double r = rim_at(std::atan2(d.z, d.x));
			g.y[k] = (float)(level(p.x, p.z) + fix[k] + 0.08);
			g.share[k] = (float)((1.0 - smoothstep(r - 10.0, r + FADE - 10.0, len(d))) * (is_bad(p) ? 0.0 : 1.0));
		}
	}
	std::vector<float> t(g.share.size());
	for (int pass = 0; pass < 2; pass++) {
		t = g.share;
		for (int j = 1; j + 1 < g.h; j++) {
			for (int i = 1; i + 1 < g.w; i++) {
				size_t k = (size_t)j * g.w + i;
				g.share[k] = t[k] * 0.4f + (t[k - 1] + t[k + 1] + t[k - g.w] + t[k + g.w]) * 0.15f;
			}
		}
	}
	out.extent = far + FADE;
	// The height of a lot's own street or road beside a point.
	auto street_y = [&](const Lot &l, Pt at, double &h) {
		double best = 40.0 * 40.0;
		auto look = [&](const auto &road) {
			for (size_t i = 0; i + 1 < road.x.size(); i++) {
				Pt a{ road.x[i], road.z[i] }, e{ road.x[i + 1] - a.x, road.z[i + 1] - a.z }, r = at - a;
				const double t = clamp01(dot(r, e) / std::max(dot(e, e), 1e-6)), d = len(r - e * t);
				if (d * d < best) {
					best = d * d;
					h = lerp((double)road.y[i], (double)road.y[i + 1], t);
				}
			}
		};
		if (l.street >= 0 && l.street < (int)out.streets.size()) {
			look(out.streets[l.street]);
		} else if (l.arm >= 0 && l.arm < (int)in.arms.size()) {
			look(in.arms[l.arm]);
		}
		return best < 40.0 * 40.0;
	};
	auto settle = [&](Lot &l) {
		Pt face{ std::sin(l.yaw), std::cos(l.yaw) }, side = right_of(face);
		double y = 0.0;
		for (double u : { -0.4, 0.0, 0.4 }) {
			for (double v : { -0.35, 0.05, 0.45 }) {
				double h = 0.0, w = 0.0;
				g.at(l.x + side.x * u * l.w + face.x * v * l.d, l.z + side.z * u * l.w + face.z * v * l.d, h, w);
				y += h / 9.0;
			}
		}
		// Never far from the level of the street it opens onto.
		double front = 0.0, w = 0.0;
		g.at(l.x + face.x * l.d * 0.5, l.z + face.z * l.d * 0.5, front, w);
		double most = std::clamp(l.d * 0.03, 0.3, 1.6);
		l.y = std::clamp(y, front - most, front + most);
		if (driven_onto(l.kind)) {
			// Its paving is one level sheet, so it lies at the height of the street where one drives in: at the gate, which
			// is at one end of the front of a depot or a car park, and in the middle of the others (front_hedge in kit_places.cpp
			// closes the rest). A long trailer would hang on any edge between them.
			const bool gated = l.kind == DEPOT || l.kind == BUS_DEPOT || l.kind == CAR_PARK;
			const double one = l.w * 0.5 - (l.kind == BUS_DEPOT ? 7.75 : 7.5);
			const double part = l.kind == FUEL ? 0.24 * l.w : (l.kind == SERVICES ? 0.32 * l.w : 5.0);
			double sum = 0.0;
			int seen = 0;
			for (double u : { gated ? one : -part, gated ? one : 0.0, gated ? one : part }) {
				Pt at{ l.x + side.x * u + face.x * l.d * 0.5, l.z + side.z * u + face.z * l.d * 0.5 };
				double h = 0.0;
				if (street_y(l, at, h)) {
					sum += h;
					seen++;
				}
			}
			l.y = seen > 0 ? sum / seen : front;
		}
	};
	for (Lot &l : out.lots) {
		settle(l);
	}
	for (Lot &l : out.facilities) {
		settle(l);
	}
}

Plan Planner::run() {
	survey();
	find_rim();
	sway = rng.r(-PI, PI);
	old_side = rng.r(-PI, PI);
	works_side = rng.r(-PI, PI);
	works_half = in.type == 3 ? rng.r(0.5, 0.85) : (in.type == 2 && rng.odds(0.7) ? rng.r(0.32, 0.55) : 0.0);
	has_core = in.type == 3 && rng.odds(0.6);
	block_scale = rng.r(0.9, 1.16);
	grid_share = in.type == 3 ? (in.style == 2 || in.style == 5 ? 0.85 : 0.4) : (in.style == 2 ? 0.5 : 0.12);
	for (double &a : grid_angle) {
		a = rng.r(0.0, PI * 0.5);
	}
	lanes_left = in.type == 1 ? 1 + (int)(R / 62.0) + rng.below(3) : 1 << 30;
	make_wishes();
	if (!start()) {
		return Plan();
	}
	// The middle is where the spokes meet.
	double nearest = 1e18;
	for (size_t v = 0; v < map.verts.size(); v++) {
		double d = len(map.verts[v].p - c);
		if (d < nearest) {
			nearest = d;
			middle_vert = (int)v;
		}
	}
	if (in.type == 3) {
		if (has_core) {
			lay_ring(rng.r(0.2, 0.27), 2, 0.3, 0.1);
		}
		lay_ring(rng.r(0.54, 0.68), 1, 0.35, 0.06);
	} else if (in.type == 2 && rng.odds(0.62)) {
		// One dice after the other: in one call, compilers differ in which they roll first, and so would the towns.
		double share = rng.r(0.42, 0.62);
		lay_ring(share, rng.odds(0.5) ? 1 : 2, 0.4, 0.2);
	}
	for (size_t f = 1; f < map.faces.size(); f++) {
		map.faces[f].grid = rng.odds(grid_share) ? 4 + rng.below(4) : 0;
	}
	divide_all();
	finish_streets();
	set_levels();
	make_lots();
	add_stops();
	// Stations lie outside, by the line (see world_rails.cpp). The block set aside for one is a car park, changed only
	// now, so that everything round it and the taxi rank beside it are where they would be.
	for (Lot &l : out.facilities) {
		if (l.kind == STATION) {
			l.kind = l.use = CAR_PARK;
		}
	}
	make_ground();
	return std::move(out);
}

} // namespace

// How far out the kerbs of neighbouring roads meet, and room for the corner.
void shape_junction(Junction &j, double corner) {
	size_t n = j.arms.size();
	double reach = 7.0;
	for (size_t k = 0; k < n && n > 1; k++) {
		const ArmRef &a = j.arms[k], &b = j.arms[(k + 1) % n];
		double turn = b.angle - a.angle;
		if (turn <= 0.0) {
			turn += 2.0 * PI;
		}
		if (turn > 2.75) {
			reach = std::max(reach, 0.7 * std::max(a.half, b.half) + 2.0);
			continue;
		}
		double s = std::max(std::sin(turn), 0.25);
		double ca = (b.half + a.half * std::cos(turn)) / s, cb = (a.half + b.half * std::cos(turn)) / s;
		double round_off = corner / std::max(std::tan(turn * 0.5), 0.35);
		reach = std::max(reach, std::max(ca, cb) + round_off);
	}
	j.radius = std::min(reach, 26.0);
}

// Bends the height y of a road, at metres along it, evenly out of the plane it lies on up to sample
// ia, and into the one it lies on from ib. A short road is one even curve from end to end.
void ease_profile(std::vector<double> &y, const std::vector<double> &at, size_t ia, size_t ib) {
	if (ib <= ia + 1) {
		return;
	}
	const double run = at[ib] - at[ia];
	const double ga = ia > 0 ? (y[ia] - y[ia - 1]) / std::max(at[ia] - at[ia - 1], 1e-6) : (y[ib] - y[ia]) / run;
	const double gb = ib + 1 < y.size() ? (y[ib + 1] - y[ib]) / std::max(at[ib + 1] - at[ib], 1e-6) : (y[ib] - y[ia]) / run;
	const double free = smoothstep(45.0, 110.0, run), room = std::clamp(run * 0.5, 3.0, 40.0);
	const double ya = y[ia], yb = y[ib];
	for (size_t i = ia + 1; i < ib; i++) {
		const double d = at[i] - at[ia], t = d / run, t2 = t * t, t3 = t2 * t;
		const double even = ya * (2.0 * t3 - 3.0 * t2 + 1.0) + yb * (3.0 * t2 - 2.0 * t3) + ga * run * (t3 - 2.0 * t2 + t) + gb * run * (t3 - t2);
		double own = lerp(y[i], ya + ga * d, 1.0 - smoothstep(0.0, room, d));
		own = lerp(own, yb - gb * (run - d), 1.0 - smoothstep(0.0, room, run - d));
		y[i] = lerp(even, own, free);
	}
}

bool Ground::at(double x, double z, double &height, double &how_much) const {
	double fx = (x - x0) / step, fz = (z - z0) / step;
	if (w == 0 || fx < 0.0 || fz < 0.0 || fx >= w - 1 || fz >= h - 1) {
		how_much = 0.0;
		return false;
	}
	int i = (int)fx, j = (int)fz;
	double u = fx - i, v = fz - j;
	size_t k = (size_t)j * w + i;
	how_much = lerp(lerp((double)share[k], (double)share[k + 1], u), lerp((double)share[k + w], (double)share[k + w + 1], u), v);
	height = lerp(lerp((double)y[k], (double)y[k + 1], u), lerp((double)y[k + w], (double)y[k + w + 1], u), v);
	return how_much > 0.0;
}

Plan plan(const Input &in) {
	Planner p(in);
	return p.run();
}

} // namespace town
