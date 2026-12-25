// Shared by the parts of WorldGen that need to know what grows where.
#pragma once

#include "world_gen.h"

namespace godot {

// How thickly trees stand here, 0 to 1. Also how much of the ground is farmland,
// how much of that is hedgerow, and a number of its own for each field.
double tree_density(uint64_t seed, double x, double z, double h, double ny, const WorldGen::Fields &f, double &farm_out, double &hedge_out, double &tint_out);

// The field a place belongs to: a number of its own (0 to 1), the way its rows run
// (v grows from row to row), and how far it is to the hedge.
struct Plot {
	double u = 0.0, v = 0.0, edge = 1e9, tint = 0.0;
};
Plot plot_at(uint64_t seed, double x, double z);

// What a field is used for, from its number. The terrain shader has the same list.
enum Crop { CROP_PASTURE, CROP_WHEAT, CROP_RAPE, CROP_MAIZE, CROP_PLOUGHED, CROP_VINES, CROP_ORCHARD };
inline Crop crop_of(double tint) {
	return tint < 0.3 ? CROP_PASTURE : tint < 0.5 ? CROP_WHEAT : tint < 0.62 ? CROP_RAPE : tint < 0.74 ? CROP_MAIZE : tint < 0.84 ? CROP_PLOUGHED : tint < 0.92 ? CROP_VINES : CROP_ORCHARD;
}

} // namespace godot
