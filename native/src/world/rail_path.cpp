#include "rail_path.h"

#include "../util/noise.h"

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

using namespace fnoise;

static const double TRACK = 2.1; // from the middle of the line to that of each track
static const double POINTS_FROM = 300.0, POINTS_TO = 200.0; // where trains change over to the other track before a last station

size_t RailPath::find(double at) const {
	// Points are evenly spaced but for the seams, so the guess is nearly always right.
	const size_t n = s.size();
	const double step = (s[n - 1] - s[0]) / (double)(n - 1);
	size_t i = (size_t)std::clamp((at - s[0]) / step, 0.0, (double)(n - 2));
	while (i + 2 < n && s[i + 1] < at) {
		i++;
	}
	while (i > 0 && s[i] > at) {
		i--;
	}
	return i;
}

double RailPath::lane(double at, int dir) const {
	const double own = dir > 0 ? TRACK : -TRACK;
	if (dir < 0 && ends_a) {
		return lerp(-own, own, smoothstep(from + POINTS_TO, from + POINTS_FROM, at));
	}
	if (dir > 0 && ends_b) {
		return lerp(own, -own, smoothstep(to - POINTS_FROM, to - POINTS_TO, at));
	}
	return own;
}

void RailPath::spot(double at, int dir, double (&out)[6]) const {
	const size_t n = s.size();
	const size_t i = find(at);
	const double t = std::clamp((at - s[i]) / std::max(s[i + 1] - s[i], 1e-9), 0.0, 1.0);
	auto way = [&](size_t k, double &wx, double &wy, double &wz) {
		const size_t a = k > 0 ? k - 1 : 0, b = std::min(k + 1, n - 1);
		wx = x[b] - x[a];
		wy = y[b] - y[a];
		wz = z[b] - z[a];
		const double l = std::sqrt(wx * wx + wz * wz) + 1e-9;
		wx /= l;
		wy /= l;
		wz /= l;
	};
	double ax, ay, az, bx, by, bz;
	way(i, ax, ay, az);
	way(i + 1, bx, by, bz);
	double tx = lerp(ax, bx, t), tz = lerp(az, bz, t);
	const double l = std::hypot(tx, tz) + 1e-9;
	tx /= l;
	tz /= l;
	const double side = lane(at, dir);
	out[0] = lerp(x[i], x[i + 1], t) - tz * side;
	out[1] = lerp(y[i], y[i + 1], t);
	out[2] = lerp(z[i], z[i + 1], t) + tx * side;
	out[3] = tx;
	out[4] = lerp(ay, by, t);
	out[5] = tz;
}

Transform3D RailPath::pose(double at, int dir, double half, double ox, double oz) const {
	Transform3D t;
	if (s.size() < 3) {
		return t;
	}
	double a[6], b[6];
	spot(at + half * dir, dir, a); // the front bogie
	spot(at - half * dir, dir, b);
	const Vector3 back = Vector3((float)(b[0] - a[0]), (float)(b[1] - a[1]), (float)(b[2] - a[2])).normalized();
	const Vector3 right = Vector3(0, 1, 0).cross(back).normalized();
	t.basis = Basis(right, back.cross(right), back);
	t.origin = Vector3((float)((a[0] + b[0]) * 0.5 - ox), (float)((a[1] + b[1]) * 0.5), (float)((a[2] + b[2]) * 0.5 - oz));
	return t;
}

void RailPath::place(const Array &cars, const PackedFloat32Array &offsets, const PackedFloat32Array &halves, double at, int dir, double ox, double oz) const {
	for (int64_t i = 0; i < cars.size(); i++) {
		Node3D *node = Object::cast_to<Node3D>(cars[i]);
		if (node) {
			node->set_transform(pose(at + offsets[i] * dir, dir, halves[i], ox, oz));
		}
	}
}

double RailPath::nearest(double px, double pz) const {
	double best = 1e18, at = 0.0;
	for (size_t i = 0; i + 1 < s.size(); i++) {
		const double dx = x[i + 1] - x[i], dz = z[i + 1] - z[i], l2 = dx * dx + dz * dz + 1e-12;
		const double u = clamp01(((px - x[i]) * dx + (pz - z[i]) * dz) / l2);
		const double ex = x[i] + dx * u - px, ez = z[i] + dz * u - pz, d = ex * ex + ez * ez;
		if (d < best) {
			best = d;
			at = lerp(s[i], s[i + 1], u);
		}
	}
	return at;
}

double RailPath::gap(double px, double pz) const {
	if (s.size() < 3) {
		return 1e9;
	}
	const double at = nearest(px, pz);
	const size_t i = find(at);
	const double t = std::clamp((at - s[i]) / std::max(s[i + 1] - s[i], 1e-9), 0.0, 1.0);
	return std::hypot(lerp(x[i], x[i + 1], t) - px, lerp(z[i], z[i + 1], t) - pz);
}

void RailPath::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begins"), &RailPath::begins);
	ClassDB::bind_method(D_METHOD("finishes"), &RailPath::finishes);
	ClassDB::bind_method(D_METHOD("lane", "at", "dir"), &RailPath::lane);
	ClassDB::bind_method(D_METHOD("pose", "at", "dir", "half", "ox", "oz"), &RailPath::pose);
	ClassDB::bind_method(D_METHOD("place", "cars", "offsets", "halves", "at", "dir", "ox", "oz"), &RailPath::place);
	ClassDB::bind_method(D_METHOD("nearest", "x", "z"), &RailPath::nearest);
	ClassDB::bind_method(D_METHOD("gap", "x", "z"), &RailPath::gap);
}

} // namespace godot
