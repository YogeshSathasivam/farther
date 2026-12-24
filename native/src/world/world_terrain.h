// Shared by the parts of WorldGen that need to know what grows where.
#pragma once

#include "world_gen.h"

namespace godot {

// How thickly trees stand here, 0 to 1. Also how much of the ground is farmland,
// how much of that is hedgerow, and a number of its own for each field.
double tree_density(uint64_t seed, double x, double z, double h, double ny, const WorldGen::Fields &f, double &farm_out, double &hedge_out, double &tint_out);

} // namespace godot
