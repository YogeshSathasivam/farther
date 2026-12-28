// The land as the maps show it: one square of the tile pyramid at a time.
// The picture is not made here. Each point gets its height, the light on it and what
// covers it, and a shader paints that by day or by night, at any size.

#include "land.h"
#include "world_gen.h"
#include "world_terrain.h"

#include "../util/noise.h"

#include <godot_cpp/core/math.hpp>

#include <algorithm>
#include <cmath>
#include <vector>

namespace godot {

using namespace fnoise;

// Metres of water over a point, below zero on dry land. Rivers too narrow for these steps are left
// out: the maps draw those as lines. Well away from any water it is always the same, because the
// level of a lake is only known near it, and a sudden change would look like a shore.
static constexpr double DRY = -1.5;

static double water_over(const Land &land, double x, double z, double h, double step) {
	double deep = Land::SEA - h;
	if (step > 48.0) {
		return std::max(deep, DRY);
	}
	Land::Water w;
	land.water(x, z, w);
	if (w.lake > -1e8) {
		deep = std::max(deep, w.lake - h);
	}
	if (w.gap < 60.0 && w.half * 2.0 > step * 2.5) {
		deep = std::max(deep, w.gap <= 0.0 ? std::max(w.level - h, 0.6) : -0.1 - w.gap * 0.2);
	}
	return std::max(deep, DRY);
}

// A square of n steps a side with its corner at x0, z0. There is a point on every corner
// and one row more all round, so neighbours share their edges and join without a seam.
//   ground: four half floats a point: height over "base", light (-1 to 1), water over the ground (below zero on dry land), farmland
//   cover:  four bytes a point: forest, sand, rock, snow
Dictionary WorldGen::map_tile(double x0, double z0, double step, int64_t n) const {
	Dictionary out;
	if (n < 2 || n > 1024 || !(step > 0.0)) {
		return out;
	}
	const int64_t t = n + 3; // points a side in the picture
	const int64_t w = n + 5; // and in the heights, one more all round for the slopes
	std::vector<Fields> ff((size_t)(w * w));
	std::vector<double> hh((size_t)(w * w));
	double lo = 1e18, hi = -1e18;
	for (int64_t j = 0; j < w; j++) {
		for (int64_t i = 0; i < w; i++) {
			const double x = x0 + (double)(i - 2) * step;
			const double z = z0 + (double)(j - 2) * step;
			Fields &f = ff[(size_t)(j * w + i)];
			const double h = land->height_coarse(x, z, step, f);
			hh[(size_t)(j * w + i)] = h;
			lo = std::min(lo, h);
			hi = std::max(hi, h);
		}
	}
	// Half floats are finest near zero, so heights are kept from the middle of the square,
	// except by the sea, where the shore has to be exact.
	const double base = lo < 8.0 ? 0.0 : std::floor((lo + hi) * 0.5);
	PackedByteArray ground, cover;
	ground.resize(t * t * 8);
	cover.resize(t * t * 4);
	uint16_t *g = (uint16_t *)ground.ptrw();
	uint8_t *c = cover.ptrw();
	// Things smaller than the step would only be specks.
	const double fine = 1.0 - smoothstep(10.0, 26.0, step);
	const double parcels = 1.0 - smoothstep(40.0, 110.0, step);
	const double lift = 1.0 + 1.6 * smoothstep(8.0, 160.0, step); // far out, slopes are gentler and need more light
	for (int64_t j = 0; j < t; j++) {
		for (int64_t i = 0; i < t; i++) {
			const size_t at = (size_t)((j + 1) * w + i + 1);
			const double x = x0 + (double)(i - 1) * step;
			const double z = z0 + (double)(j - 1) * step;
			const Fields &f = ff[at];
			const double h = hh[at];
			const double dx = (hh[at + 1] - hh[at - 1]) / (2.0 * step);
			const double dz = (hh[at + (size_t)w] - hh[at - (size_t)w]) / (2.0 * step);
			const double ny = 1.0 / std::sqrt(dx * dx + dz * dz + 1.0);
			// Light from the north-west, as maps have it, and a little from the west and the north so
			// that no ridge disappears.
			const double lx = dx * lift, lz = dz * lift;
			const double lit = (lx * 0.72 + lz * 0.58) / std::sqrt(lx * lx + lz * lz + 0.55);
			float rock, sand, snow, dirt;
			splat(x, z, h, ny, f, rock, sand, snow, dirt);
			double farm, hedge, tint;
			double trees = tree_density(seed, x, z, h, ny, f, farm, hedge, tint);
			trees = std::max(0.0, trees - hedge * 0.9 * (1.0 - fine));
			const double field = farm * (0.3 + 0.7 * lerp(0.5, tint, parcels));
			g[0] = Math::make_half_float((float)(h - base));
			g[1] = Math::make_half_float((float)std::clamp(lit, -1.0, 1.0));
			g[2] = Math::make_half_float((float)std::clamp(water_over(*land, x, z, h, step), -60.0, 400.0));
			g[3] = Math::make_half_float((float)field);
			g += 4;
			c[0] = (uint8_t)(clamp01(trees) * 255.0 + 0.5);
			c[1] = (uint8_t)(clamp01(sand) * 255.0 + 0.5);
			c[2] = (uint8_t)(clamp01(rock) * 255.0 + 0.5);
			c[3] = (uint8_t)(clamp01(snow) * 255.0 + 0.5);
			c += 4;
		}
	}
	// The highest point inside, if it is a real top and not just the edge of a slope.
	size_t top = 0;
	for (int64_t j = 4; j < w - 4; j++) {
		for (int64_t i = 4; i < w - 4; i++) {
			const size_t at = (size_t)(j * w + i);
			if (top == 0 || hh[at] > hh[top]) {
				top = at;
			}
		}
	}
	if (top > 0) {
		const int64_t i = (int64_t)top % w, j = (int64_t)top / w;
		if (i > 4 && j > 4 && i < w - 5 && j < w - 5) {
			PackedFloat64Array peak;
			peak.push_back(x0 + (double)(i - 2) * step);
			peak.push_back(z0 + (double)(j - 2) * step);
			peak.push_back(hh[top]);
			out["peak"] = peak;
		}
	}
	out["size"] = t;
	out["base"] = base;
	out["low"] = lo;
	out["high"] = hi;
	out["ground"] = ground;
	out["cover"] = cover;
	return out;
}

} // namespace godot
