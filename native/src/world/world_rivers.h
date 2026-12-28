// How roads and places get on with rivers and lakes. See world_rivers.cpp.
#pragma once

#include "land.h"

#include <cstdint>
#include <vector>

namespace godot {

struct WetPoint {
	float gap = 1000.0f; // metres to the nearest river
	float tx = 1.0f, tz = 0.0f; // the way it flows
	bool lake = false;
};

bool too_wet(const Land &land, double x, double z, double h, double room);
WetPoint wet_point(const Land &land, double x, double z, double h);
double wet_cost(const WetPoint &p, double dx, double dz);
void cross_water(const Land &land, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, const std::vector<double> &ground, double half_width, std::vector<double> &y, std::vector<uint8_t> &over, std::vector<uint8_t> &beside);
double dry_weight(const Land &land, double x, double z, double from_road);

} // namespace godot
