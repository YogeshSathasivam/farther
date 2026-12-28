// How roads and places get on with rivers and lakes. The rest of the road network
// calls these few functions and need not know anything else about water.

#include "world_gen.h"
#include "world_rivers.h"

#include "../util/noise.h"

#include <algorithm>
#include <cmath>

namespace godot {

using namespace fnoise;

// No junction, and so no village or town, stands in or right beside water.
bool too_wet(const Land &land, double x, double z, double h, double room) {
	Land::Water w;
	land.water(x, z, w);
	return w.gap < room || w.lake > h - 1.5;
}

WetPoint wet_point(const Land &land, double x, double z, double h) {
	Land::Water w;
	land.water(x, z, w);
	return { (float)std::min(w.gap, 1000.0), (float)w.tx, (float)w.tz, w.lake > h };
}

// What a step of a road costs beyond the usual when there is water at its end. Going
// along beside a river costs much more than going straight over it, so roads
// keep away from the banks and cross at right angles.
double wet_cost(const WetPoint &p, double dx, double dz) {
	const double len = std::sqrt(dx * dx + dz * dz);
	if (p.lake) {
		return len * 9.0;
	}
	if (p.gap > 45.0f) {
		return 0.0;
	}
	const double along = (dx * p.tx + dz * p.tz) / len;
	return len * (1.0 + 7.0 * along * along) * (1.0 - clamp01(p.gap / 45.0));
}

// Lifts a road's heights over the water it crosses, with a long ramp on both sides, and
// says where it needs a bridge and where the ground beside it is no place to build.
void cross_water(const Land &land, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, const std::vector<double> &ground, double half_width, std::vector<double> &y, std::vector<uint8_t> &over, std::vector<uint8_t> &beside) {
	const size_t n = x.size();
	over.assign(n, 0);
	beside.assign(n, 0);
	std::vector<double> lift(n, 0.0);
	for (size_t i = 0; i < n; i++) {
		Land::Water w;
		land.water(x[i], z[i], w);
		const size_t i0 = i > 0 ? i - 1 : 0, i1 = i + 1 < n ? i + 1 : n - 1;
		const double dx = x[i1] - x[i0], dz = z[i1] - z[i0], dl = std::sqrt(dx * dx + dz * dz) + 1e-9;
		for (double side : { -1.0, 0.0, 1.0 }) {
			Land::Water b;
			const double off = side * (half_width + 20.0);
			land.water(x[i] - dz / dl * off, z[i] + dx / dl * off, b);
			beside[i] = beside[i] || b.gap < 16.0 || b.lake > ground[i] - 0.5;
		}
		double level = -1e9;
		if (w.gap < half_width + 2.0) {
			level = w.level + 0.10 * std::min(w.half, 12.0);
		}
		if (w.lake > ground[i]) {
			level = std::max(level, w.lake);
		}
		if (level < -1e8) {
			continue;
		}
		over[i] = 1;
		const double need = level + 2.3 - y[i];
		if (need <= 0.0) {
			continue;
		}
		const double ramp = std::clamp(need * 22.0, 120.0, 360.0); // the higher, the longer
		for (size_t k = i; k < n && s[k] - s[i] < ramp; k++) {
			lift[k] = std::max(lift[k], need * (1.0 - smoothstep(12.0, ramp, s[k] - s[i])));
		}
		for (size_t k = i; k-- > 0 && s[i] - s[k] < ramp;) {
			lift[k] = std::max(lift[k], need * (1.0 - smoothstep(12.0, ramp, s[i] - s[k])));
		}
	}
	// The strongest of several lifts has corners in it where one takes over from another.
	std::vector<double> soft(n);
	for (int pass = 0; pass < 3; pass++) {
		for (size_t i = 0; i < n; i++) {
			double sum = 0.0;
			for (int k = -2; k <= 2; k++) {
				sum += lift[(size_t)std::clamp<int64_t>((int64_t)i + k, 0, (int64_t)n - 1)];
			}
			soft[i] = sum / 5.0;
		}
		lift.swap(soft);
	}
	for (size_t i = 0; i < n; i++) {
		y[i] += lift[i];
	}
	// No bridge where the ground beside the water already reaches the road, and one long
	// bridge rather than two with a few metres of bank between them.
	for (size_t i = 0; i < n; i++) {
		if (over[i] && ground[i] > y[i] - 0.9) {
			over[i] = 0;
		}
	}
	size_t last = n;
	for (size_t i = 0; i < n; i++) {
		if (!over[i]) {
			continue;
		}
		if (last < i && s[i] - s[last] < 66.0) {
			bool open = true;
			for (size_t k = last + 1; k < i; k++) {
				open = open && ground[k] < y[k] - 0.4;
			}
			for (size_t k = last + 1; open && k < i; k++) {
				over[k] = 1;
			}
		}
		last = i;
	}
}

// Earthworks stop at the water's edge, except right under the road itself.
double dry_weight(const Land &land, double x, double z, double from_road) {
	if (from_road <= 0.0) {
		return 1.0;
	}
	Land::Water w;
	land.water(x, z, w);
	if (w.gap > 6.0 && w.under <= 0.0) {
		return 1.0;
	}
	return lerp(1.0, smoothstep(0.0, 6.0, w.gap) * (1.0 - w.under), smoothstep(0.0, 4.0, from_road));
}

} // namespace godot
