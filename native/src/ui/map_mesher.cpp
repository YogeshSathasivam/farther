#include "map_mesher.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

static constexpr int LF = 10; // floats for a point of a line
static constexpr int FF = 12; // and of a face

// Leaves out points that lie within the tolerance of a straight line between their neighbours.
void MapMesher::simplify(const std::vector<P> &in, double tolerance, std::vector<P> &out) {
	out.clear();
	const size_t n = in.size();
	if (n < 3) {
		out = in;
		return;
	}
	std::vector<uint8_t> keep(n, 0);
	keep[0] = keep[n - 1] = 1;
	std::vector<std::pair<size_t, size_t>> todo{ { 0, n - 1 } };
	const double t2 = tolerance * tolerance;
	while (!todo.empty()) {
		const auto [a, b] = todo.back();
		todo.pop_back();
		if (b - a < 2) {
			continue;
		}
		const double dx = in[b].x - in[a].x, dz = in[b].z - in[a].z;
		const double len2 = dx * dx + dz * dz;
		double worst = -1.0;
		size_t at = a;
		for (size_t i = a + 1; i < b; i++) {
			const double px = in[i].x - in[a].x, pz = in[i].z - in[a].z;
			const double t = len2 > 1e-9 ? std::clamp((px * dx + pz * dz) / len2, 0.0, 1.0) : 0.0;
			const double ex = px - dx * t, ez = pz - dz * t;
			const double e = ex * ex + ez * ez;
			if (e > worst) {
				worst = e;
				at = i;
			}
		}
		if (worst > t2) {
			keep[at] = 1;
			todo.push_back({ a, at });
			todo.push_back({ at, b });
		}
	}
	for (size_t i = 0; i < n; i++) {
		if (keep[i]) {
			out.push_back(in[i]);
		}
	}
}

// A line as a strip with a point each side of its middle. Corners are mitred when gentle and
// rounded when sharp; the ends are round when asked for. With along below zero, the points know
// how far along they are.
void MapMesher::line(Lines &to, const std::vector<P> &src, double hw, int cls, int pattern, bool cap_a, bool cap_b, double along) {
	std::vector<P> p;
	p.reserve(src.size());
	for (const P &q : src) {
		if (p.empty() || std::hypot(q.x - p.back().x, q.z - p.back().z) > 0.05) {
			p.push_back(q);
		}
	}
	const size_t n = p.size();
	if (n < 2) {
		return;
	}
	auto put = [&](const P &at, double ex, double ez, double across, double beyond, double s) -> int32_t {
		const int32_t k = (int32_t)(to.v.size() / LF);
		const float f[LF] = { (float)at.x, (float)at.z, (float)ex, (float)ez, (float)across, (float)beyond, (float)hw, (float)s, (float)cls, (float)pattern };
		to.v.insert(to.v.end(), f, f + LF);
		return k;
	};
	auto quad = [&](int32_t a, int32_t b, int32_t c, int32_t d) {
		const int32_t q[6] = { a, b, c, b, d, c };
		to.idx.insert(to.idx.end(), q, q + 6);
	};
	// The half circle past an end: way points out of the line.
	auto cap = [&](const P &at, double dx, double dz, double s) {
		const double nx = -dz, nz = dx;
		const int32_t a = put(at, nx, nz, 1.0, 0.0, s), b = put(at, -nx, -nz, -1.0, 0.0, s);
		const int32_t c = put(at, nx + dx, nz + dz, 1.0, 1.0, s), d = put(at, -nx + dx, -nz + dz, -1.0, 1.0, s);
		quad(a, b, c, d);
	};
	const bool told = along < 0.0;
	double s = told ? p[0].s : along;
	double dx = p[1].x - p[0].x, dz = p[1].z - p[0].z;
	double len = std::hypot(dx, dz);
	dx /= len;
	dz /= len;
	if (cap_a) {
		cap(p[0], -dx, -dz, s);
	}
	int32_t l = put(p[0], -dz, dx, 1.0, 0.0, s), r = put(p[0], dz, -dx, -1.0, 0.0, s);
	for (size_t i = 1; i < n; i++) {
		s = told ? p[i].s : s + len;
		if (i == n - 1) {
			const int32_t l2 = put(p[i], -dz, dx, 1.0, 0.0, s), r2 = put(p[i], dz, -dx, -1.0, 0.0, s);
			quad(l, r, l2, r2);
			if (cap_b) {
				cap(p[i], dx, dz, s);
			}
			break;
		}
		double ex = p[i + 1].x - p[i].x, ez = p[i + 1].z - p[i].z;
		const double len2 = std::hypot(ex, ez);
		ex /= len2;
		ez /= len2;
		const double c = dx * ex + dz * ez;
		if (c > 0.5) {
			double mx = -(dz + ez), mz = dx + ex;
			const double ml = std::hypot(mx, mz);
			mx /= ml;
			mz /= ml;
			const double grow = 1.0 / std::max(mx * -dz + mz * dx, 0.5);
			const int32_t l2 = put(p[i], mx * grow, mz * grow, 1.0, 0.0, s), r2 = put(p[i], -mx * grow, -mz * grow, -1.0, 0.0, s);
			quad(l, r, l2, r2);
			l = l2;
			r = r2;
		} else {
			const int32_t l2 = put(p[i], -dz, dx, 1.0, 0.0, s), r2 = put(p[i], dz, -dx, -1.0, 0.0, s);
			quad(l, r, l2, r2);
			cap(p[i], dx, dz, s);
			cap(p[i], -ex, -ez, s);
			l = put(p[i], -ez, ex, 1.0, 0.0, s);
			r = put(p[i], ez, -ex, -1.0, 0.0, s);
		}
		dx = ex;
		dz = ez;
		len = len2;
	}
}

void MapMesher::dot(Lines &to, double x, double z, double radius, int cls) {
	const int32_t k = (int32_t)(to.v.size() / LF);
	for (int i = 0; i < 4; i++) {
		const float ex = i & 1 ? 1.0f : -1.0f, ez = i & 2 ? 1.0f : -1.0f;
		const float f[LF] = { (float)x, (float)z, ex, ez, ex, ez, (float)radius, 0.0f, (float)cls, 0.0f };
		to.v.insert(to.v.end(), f, f + LF);
	}
	const int32_t q[6] = { k, k + 1, k + 2, k + 1, k + 3, k + 2 };
	to.idx.insert(to.idx.end(), q, q + 6);
}

// A closed shape cut into triangles, one ear at a time.
void MapMesher::polygon(Faces &to, std::vector<P> p, int cls) {
	while (p.size() > 3 && std::hypot(p.front().x - p.back().x, p.front().z - p.back().z) < 0.05) {
		p.pop_back();
	}
	const size_t n = p.size();
	if (n < 3 || n > 4096) {
		return;
	}
	double area = 0.0;
	for (size_t i = 0; i < n; i++) {
		const P &a = p[i], &b = p[(i + 1) % n];
		area += a.x * b.z - b.x * a.z;
	}
	if (area < 0.0) {
		std::reverse(p.begin(), p.end());
	}
	const int32_t k = (int32_t)(to.v.size() / FF);
	for (const P &q : p) {
		const float f[FF] = { (float)q.x, 0.0f, (float)q.z, 0.0f, 1.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, (float)cls, 0.0f };
		to.v.insert(to.v.end(), f, f + FF);
	}
	auto cross = [](const P &a, const P &b, const P &c) { return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x); };
	std::vector<int32_t> left(n);
	for (size_t i = 0; i < n; i++) {
		left[i] = (int32_t)i;
	}
	size_t at = 0, tried = 0;
	while (left.size() > 3 && tried <= left.size()) {
		const size_t m = left.size();
		at %= m;
		const int32_t ia = left[(at + m - 1) % m], ib = left[at], ic = left[(at + 1) % m];
		const P &a = p[(size_t)ia], &b = p[(size_t)ib], &c = p[(size_t)ic];
		bool ear = cross(a, b, c) > 0.0;
		for (size_t i = 0; ear && i < m; i++) {
			const int32_t o = left[i];
			if (o != ia && o != ib && o != ic) {
				const P &q = p[(size_t)o];
				ear = !(cross(a, b, q) >= 0.0 && cross(b, c, q) >= 0.0 && cross(c, a, q) >= 0.0);
			}
		}
		if (ear) {
			const int32_t t[3] = { k + ia, k + ib, k + ic };
			to.idx.insert(to.idx.end(), t, t + 3);
			left.erase(left.begin() + (int64_t)at);
			tried = 0;
		} else {
			at++;
			tried++;
		}
	}
	if (left.size() == 3) {
		const int32_t t[3] = { k + left[0], k + left[1], k + left[2] };
		to.idx.insert(to.idx.end(), t, t + 3);
	}
}

// yaw is as Godot turns things: 0 has the depth along z and the width along x.
void MapMesher::flat(Faces &to, double x, double z, double yaw, double w, double d, int cls) {
	const double c = std::cos(yaw), s = std::sin(yaw);
	const int32_t k = (int32_t)(to.v.size() / FF);
	const double hw = w * 0.5, hd = d * 0.5;
	for (int i = 0; i < 4; i++) {
		const double u = i & 1 ? hw : -hw, v = i & 2 ? hd : -hd;
		const float f[FF] = { (float)(x + u * c + v * s), 0.0f, (float)(z - u * s + v * c), 0.0f, 1.0f, 0.0f, (float)u, (float)v, (float)hw, (float)hd, (float)cls, 0.0f };
		to.v.insert(to.v.end(), f, f + FF);
	}
	const int32_t q[6] = { k, k + 1, k + 2, k + 1, k + 3, k + 2 };
	to.idx.insert(to.idx.end(), q, q + 6);
}

void MapMesher::box(Faces &to, double x, double z, double yaw, double w, double d, double h, int cls, double tone) {
	const double c = std::cos(yaw), s = std::sin(yaw);
	const double hw = w * 0.5, hd = d * 0.5;
	auto put = [&](double u, double y, double v, double nu, double ny, double nv, double a, double b, double ha, double hb) {
		const float f[FF] = { (float)(x + u * c + v * s), (float)y, (float)(z - u * s + v * c), (float)(nu * c + nv * s), (float)ny, (float)(-nu * s + nv * c), (float)a, (float)b, (float)ha, (float)hb, (float)cls, (float)tone };
		to.v.insert(to.v.end(), f, f + FF);
	};
	auto quad = [&]() {
		const int32_t k = (int32_t)(to.v.size() / FF) - 4;
		const int32_t q[6] = { k, k + 1, k + 2, k + 1, k + 3, k + 2 };
		to.idx.insert(to.idx.end(), q, q + 6);
	};
	for (int i = 0; i < 4; i++) {
		const double u = i & 1 ? hw : -hw, v = i & 2 ? hd : -hd;
		put(u, h, v, 0.0, 1.0, 0.0, u, v, hw, hd);
	}
	quad();
	for (int side = 0; side < 4; side++) {
		const double nu = side == 0 ? 1.0 : (side == 1 ? -1.0 : 0.0), nv = side == 2 ? 1.0 : (side == 3 ? -1.0 : 0.0);
		const double half = nu != 0.0 ? hd : hw;
		for (int i = 0; i < 4; i++) {
			const double t = i & 1 ? half : -half, y = i & 2 ? h : 0.0;
			put(nu != 0.0 ? nu * hw : t, y, nv != 0.0 ? nv * hd : t, nu, 0.0, nv, t, y - h * 0.5, half, h * 0.5);
		}
		quad();
	}
}

Array MapMesher::arrays(const Lines &l) {
	Array out;
	if (l.empty()) {
		return out;
	}
	const int64_t n = (int64_t)(l.v.size() / LF);
	PackedVector3Array v;
	PackedVector2Array uv, uv2;
	PackedColorArray col;
	PackedFloat32Array push;
	v.resize(n);
	uv.resize(n);
	uv2.resize(n);
	col.resize(n);
	push.resize(n * 2);
	Vector3 *pv = v.ptrw();
	Vector2 *pu = uv.ptrw(), *pw = uv2.ptrw();
	Color *pc = col.ptrw();
	float *pp = push.ptrw();
	const float *f = l.v.data();
	for (int64_t i = 0; i < n; i++, f += LF) {
		pv[i] = Vector3(f[0], 0.0f, f[1]);
		pp[i * 2] = f[2];
		pp[i * 2 + 1] = f[3];
		pw[i] = Vector2(f[4], f[5]);
		pu[i] = Vector2(f[6], f[7]);
		pc[i] = Color(f[8] / 255.0f, f[9] / 255.0f, 0.0f, 1.0f);
	}
	PackedInt32Array idx;
	idx.resize((int64_t)l.idx.size());
	std::copy(l.idx.begin(), l.idx.end(), idx.ptrw());
	out.resize(Mesh::ARRAY_MAX);
	out[Mesh::ARRAY_VERTEX] = v;
	out[Mesh::ARRAY_COLOR] = col;
	out[Mesh::ARRAY_TEX_UV] = uv;
	out[Mesh::ARRAY_TEX_UV2] = uv2;
	out[Mesh::ARRAY_CUSTOM0] = push;
	out[Mesh::ARRAY_INDEX] = idx;
	return out;
}

Array MapMesher::arrays(const Faces &l) {
	Array out;
	if (l.empty()) {
		return out;
	}
	const int64_t n = (int64_t)(l.v.size() / FF);
	PackedVector3Array v, nn;
	PackedVector2Array uv, uv2;
	PackedColorArray col;
	v.resize(n);
	nn.resize(n);
	uv.resize(n);
	uv2.resize(n);
	col.resize(n);
	Vector3 *pv = v.ptrw(), *pn = nn.ptrw();
	Vector2 *pu = uv.ptrw(), *pw = uv2.ptrw();
	Color *pc = col.ptrw();
	const float *f = l.v.data();
	for (int64_t i = 0; i < n; i++, f += FF) {
		pv[i] = Vector3(f[0], f[1], f[2]);
		pn[i] = Vector3(f[3], f[4], f[5]);
		pu[i] = Vector2(f[6], f[7]);
		pw[i] = Vector2(f[8], f[9]);
		pc[i] = Color(f[10] / 255.0f, f[11], 0.0f, 1.0f);
	}
	PackedInt32Array idx;
	idx.resize((int64_t)l.idx.size());
	std::copy(l.idx.begin(), l.idx.end(), idx.ptrw());
	out.resize(Mesh::ARRAY_MAX);
	out[Mesh::ARRAY_VERTEX] = v;
	out[Mesh::ARRAY_NORMAL] = nn;
	out[Mesh::ARRAY_COLOR] = col;
	out[Mesh::ARRAY_TEX_UV] = uv;
	out[Mesh::ARRAY_TEX_UV2] = uv2;
	out[Mesh::ARRAY_INDEX] = idx;
	return out;
}

// Everything of one piece of country. d holds, each of them only if there is any:
//   roads:   [{points, half_width, map_class, bridge, tunnel, built, median, lanes, pave, park, trim_a, trim_b}]
//   dots:    x, z, radius, class for each        rings:   x, z, radius, half width, class
//   grounds: x, z, yaw, w, d, class for each     boxes:   x, z, yaw, w, d, height, class, tone
//   shapes:  [[outline, class], ...]
//   rails:   [{points, bridge, tunnel, half_width}]     rivers: [{points, half_width}]
// Gives {ground, houses, under, minor, major, over}, each the arrays for a mesh, or empty.
Dictionary MapMesher::build(const Dictionary &d, double ox, double oz, double tolerance, bool detail) {
	Lines under, minor, major, over;
	Faces ground, houses;
	auto numbers = [&](const char *name) -> PackedFloat64Array { return d.get(name, PackedFloat64Array()); };

	Array shapes = d.get("shapes", Array());
	for (int64_t i = 0; i < shapes.size(); i++) {
		Array s = shapes[i];
		if (s.size() < 2) {
			continue;
		}
		PackedFloat64Array o = s[0];
		std::vector<P> p;
		for (int64_t k = 0; k + 1 < o.size(); k += 2) {
			p.push_back({ o[k] - ox, o[k + 1] - oz });
		}
		std::vector<P> q;
		if (p.size() > 3 && tolerance > 0.5) {
			simplify(p, tolerance * 0.5, q);
		} else {
			q = p;
		}
		polygon(ground, q.size() >= 3 ? q : p, (int)(int64_t)s[1]);
	}
	PackedFloat64Array g = numbers("grounds");
	for (int64_t i = 0; i + 5 < g.size(); i += 6) {
		flat(ground, g[i] - ox, g[i + 1] - oz, g[i + 2], g[i + 3], g[i + 4], (int)g[i + 5]);
	}
	if (detail) {
		PackedFloat64Array b = numbers("boxes");
		for (int64_t i = 0; i + 7 < b.size(); i += 8) {
			box(houses, b[i] - ox, b[i + 1] - oz, b[i + 2], b[i + 3], b[i + 4], b[i + 5], (int)b[i + 6], b[i + 7]);
		}
	}

	std::vector<P> all, part, thin;
	Array rivers = d.get("rivers", Array());
	for (int64_t i = 0; i < rivers.size(); i++) {
		Dictionary r = rivers[i];
		PackedFloat64Array pts = r.get("points", PackedFloat64Array());
		all.clear();
		for (int64_t k = 0; k + 1 < pts.size(); k += 2) {
			all.push_back({ pts[k] - ox, pts[k + 1] - oz });
		}
		simplify(all, tolerance, thin);
		line(under, thin, r.get("half_width", 6.0), RIVER, 0, true, true, 0.0);
	}

	// Small roads first, so that bigger ones lie over them.
	Array roads = d.get("roads", Array());
	std::vector<std::pair<int, int64_t>> order;
	for (int64_t i = 0; i < roads.size(); i++) {
		static const int rank[14] = { 9, 7, 8, 6, 4, 2, 3, 0, 0, 0, 0, 0, 0, 1 };
		const int c = (int)(int64_t)((Dictionary)roads[i]).get("map_class", (int64_t)SECOND);
		order.push_back({ rank[std::clamp(c, 0, 13)], i });
	}
	std::sort(order.begin(), order.end());
	// The middles of motorways come after all roads, so that no round end lies over them.
	struct Middle {
		std::vector<P> points;
		double half, from_s;
	};
	std::vector<Middle> middles;
	for (const auto &o : order) {
		Dictionary r = roads[o.second];
		const int cls = (int)(int64_t)r.get("map_class", (int64_t)SECOND);
		const double hw = std::max(0.5, (double)r.get("half_width", 3.5));
		PackedFloat64Array pts = r.get("points", PackedFloat64Array());
		PackedByteArray bridge = r.get("bridge", PackedByteArray()), tunnel = r.get("tunnel", PackedByteArray()), built = r.get("built", PackedByteArray());
		const int64_t n = pts.size() / 2;
		if (n < 2) {
			continue;
		}
		// Roads stop at the ring of a roundabout, not in its middle.
		int64_t from = 0, to = n - 1;
		const double ta = r.get("trim_a", 0.0), tb = r.get("trim_b", 0.0);
		while (ta > 0.0 && from < to - 1 && std::hypot(pts[from * 2] - pts[0], pts[from * 2 + 1] - pts[1]) < ta) {
			from++;
		}
		while (tb > 0.0 && to > from + 1 && std::hypot(pts[to * 2] - pts[n * 2 - 2], pts[to * 2 + 1] - pts[n * 2 - 1]) < tb) {
			to--;
		}
		all.clear();
		std::vector<double> gone;
		double s = 0.0;
		for (int64_t i = from; i <= to; i++) {
			const P q = { pts[i * 2] - ox, pts[i * 2 + 1] - oz };
			if (!all.empty()) {
				s += std::hypot(q.x - all.back().x, q.z - all.back().z);
			}
			all.push_back(q);
			gone.push_back(s);
		}
		auto kind_at = [&](int64_t i) -> int {
			i += from;
			if (i < tunnel.size() && tunnel[i]) {
				return 2;
			}
			return i < bridge.size() && bridge[i] ? 1 : 0;
		};
		const int64_t m = (int64_t)all.size();
		Lines &home = cls == MOTORWAY || cls == SLIP || cls == MAIN || cls == SECOND ? major : minor;
		// A motorway runs straight on into its next piece, which may be in another square: a round end would lie
		// over the middle of that.
		const bool flat_a = cls == MOTORWAY && ta <= 0.0, flat_b = cls == MOTORWAY && tb <= 0.0;
		int64_t a = 0;
		while (a < m - 1) {
			const int kind = kind_at(a);
			int64_t b = a + 1;
			while (b < m - 1 && kind_at(b) == kind) {
				b++;
			}
			part.assign(all.begin() + a, all.begin() + b + 1);
			simplify(part, tolerance, thin);
			if (kind != 2) {
				line(home, thin, hw, cls, 0, a == 0 ? !flat_a : kind == 0, b == m - 1 ? !flat_b : kind == 0, gone[(size_t)a]);
			} else {
				line(minor, thin, hw, cls, 1, false, false, gone[(size_t)a]);
			}
			if (kind == 1) {
				line(over, thin, hw, cls, 0, false, false, gone[(size_t)a]);
			}
			a = b;
		}
		const double median = r.get("median", 0.0);
		const int lanes = (int)(int64_t)r.get("lanes", 1);
		const bool one_way = r.get("one_way", false);
		if (detail) {
			const double side = (double)r.get("pave", 0.0) + (double)r.get("park", 0.0);
			if ((double)r.get("pave", 0.0) > 0.0) {
				simplify(all, tolerance, thin);
				line(under, thin, hw + side, PAVEMENT, 0, true, true, 0.0);
			}
		}
		if (median > 0.5 || (detail && !one_way && (cls == MAIN || cls == SECOND || cls == STREET || cls == MOTORWAY))) {
			// The line down the middle stops short of junctions; that of a motorway only where it ends at a
			// roundabout. Tunnels have none.
			const double clear = std::max(12.0, hw + 4.0);
			const double clear_a = cls == MOTORWAY && ta <= 0.0 ? -1.0 : clear, clear_b = cls == MOTORWAY && tb <= 0.0 ? -1.0 : clear;
			std::vector<P> mid;
			auto flush = [&](double from_s) {
				if (mid.size() >= 2) {
					simplify(mid, tolerance, thin);
					if (cls == MOTORWAY && median > 0.5) {
						middles.push_back({ thin, median * 0.5, from_s });
						mid.clear();
						return;
					}
					line(home, thin, median > 0.5 ? median * 0.5 : 0.09, median > 0.5 && (cls == MOTORWAY || cls == SLIP) ? MEDIAN : CENTRE, median > 0.5 || lanes > 1 ? 0 : 2, false, false, from_s);
				}
				mid.clear();
			};
			double from_s = 0.0;
			for (int64_t i = 0; i < m; i++) {
				if (gone[(size_t)i] < clear_a || gone[(size_t)i] > s - clear_b || kind_at(i) == 2) {
					flush(from_s);
					continue;
				}
				if (mid.empty()) {
					from_s = gone[(size_t)i];
				}
				mid.push_back(all[(size_t)i]);
			}
			flush(from_s);
			// A bridge is drawn once more above everything else, and its middle with it.
			for (int64_t i = 0; cls == MOTORWAY && median > 0.5 && i < m; i++) {
				part.clear();
				const int64_t start = i;
				while (i < m && kind_at(i) == 1) {
					part.push_back(all[(size_t)i++]);
				}
				if (!part.empty() && i < m) {
					part.push_back(all[(size_t)i]); // up to where the next stretch begins, as the bridge itself
				}
				if (part.size() >= 2) {
					simplify(part, tolerance, thin);
					line(over, thin, median * 0.5, MEDIAN, 0, false, false, gone[(size_t)start]);
				}
			}
		}
		// Built-up stretches of roads that come without blocks of their own.
		if (!(bool)r.get("has_blocks", false) && built.size() == n) {
			int64_t i = from;
			while (i <= to) {
				const int kind = built[i];
				int64_t e = i;
				while (e <= to && built[e] == kind) {
					e++;
				}
				if (kind >= 1 && kind <= 3 && e - i >= 2) {
					part.clear();
					for (int64_t k = i; k < e; k++) {
						part.push_back(all[(size_t)(k - from)]);
					}
					simplify(part, std::max(tolerance, 2.0), thin);
					line(under, thin, hw + (kind == 1 ? 26.0 : (kind == 2 ? 38.0 : 52.0)), BUILT_UP, 0, true, true, 0.0);
				}
				i = e;
			}
		}
	}
	for (const Middle &mid : middles) {
		line(major, mid.points, mid.half, MEDIAN, 0, false, false, mid.from_s);
	}
	PackedFloat64Array rings = numbers("rings");
	for (int64_t i = 0; i + 4 < rings.size(); i += 5) {
		const int c = (int)rings[i + 4];
		std::vector<P> ring;
		const int parts = 40;
		for (int k = 0; k <= parts; k++) {
			const double a = 6.283185307179586 * k / parts;
			ring.push_back({ rings[i] - ox + std::cos(a) * rings[i + 2], rings[i + 1] - oz + std::sin(a) * rings[i + 2] });
		}
		line(c <= SECOND ? major : minor, ring, rings[i + 3], c, 0, true, true, 0.0);
	}
	PackedFloat64Array dots = numbers("dots");
	for (int64_t i = 0; i + 3 < dots.size(); i += 4) {
		const int c = (int)dots[i + 3];
		dot(c <= SECOND ? major : minor, dots[i] - ox, dots[i + 1] - oz, dots[i + 2], c);
	}

	Array rails = d.get("rails", Array());
	for (int64_t i = 0; i < rails.size(); i++) {
		Dictionary r = rails[i];
		PackedFloat64Array pts = r.get("points", PackedFloat64Array());
		PackedByteArray bridge = r.get("bridge", PackedByteArray()), tunnel = r.get("tunnel", PackedByteArray());
		const double hw = r.get("half_width", 1.6);
		const int64_t m = pts.size() / 2;
		auto kind_at = [&](int64_t k) -> int { return k < tunnel.size() && tunnel[k] ? 2 : (k < bridge.size() && bridge[k] ? 1 : 0); };
		all.clear();
		for (int64_t k = 0; k < m; k++) {
			all.push_back({ pts[k * 2] - ox, pts[k * 2 + 1] - oz });
		}
		int64_t a = 0;
		double s = 0.0;
		while (a < m - 1) {
			const int kind = kind_at(a);
			int64_t b = a + 1;
			while (b < m - 1 && kind_at(b) == kind) {
				b++;
			}
			part.assign(all.begin() + a, all.begin() + b + 1);
			simplify(part, tolerance, thin);
			line(kind == 1 ? over : minor, thin, hw, RAIL, kind == 2 ? 1 : 3, false, false, s);
			for (int64_t k = a; k < b; k++) {
				s += std::hypot(all[(size_t)k + 1].x - all[(size_t)k].x, all[(size_t)k + 1].z - all[(size_t)k].z);
			}
			a = b;
		}
	}

	Dictionary out;
	out["ground"] = arrays(ground);
	out["houses"] = arrays(houses);
	out["under"] = arrays(under);
	out["minor"] = arrays(minor);
	out["major"] = arrays(major);
	out["over"] = arrays(over);
	return out;
}

// One line by itself, such as the route.
Array MapMesher::ribbon(const PackedFloat64Array &points, double ox, double oz, double tolerance, double half_width, int64_t cls) {
	std::vector<P> all, thin;
	double s = 0.0;
	for (int64_t k = 0; k + 1 < points.size(); k += 2) {
		P q = { points[k] - ox, points[k + 1] - oz };
		if (!all.empty()) {
			s += std::hypot(q.x - all.back().x, q.z - all.back().z);
		}
		q.s = s;
		all.push_back(q);
	}
	simplify(all, tolerance, thin);
	Lines to;
	line(to, thin, half_width, (int)cls, 0, true, true, -1.0);
	return arrays(to);
}

void MapMesher::_bind_methods() {
	ClassDB::bind_static_method("MapMesher", D_METHOD("build", "data", "origin_x", "origin_z", "tolerance", "detail"), &MapMesher::build);
	ClassDB::bind_static_method("MapMesher", D_METHOD("ribbon", "points", "origin_x", "origin_z", "tolerance", "half_width", "line_class"), &MapMesher::ribbon);
}

} // namespace godot
