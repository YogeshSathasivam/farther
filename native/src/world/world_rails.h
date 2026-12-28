// Railway lines: where they run, how high, and how roads get across them. See world_rails.cpp.
#pragma once

#include <cstdint>
#include <memory>
#include <vector>

namespace godot {

// A place on a line where trains call: a station beside a settlement, or in empty
// country just the point where two lengths of line meet.
struct RailStop {
	double x = 0.0, z = 0.0, y = 0.0; // the middle of the platforms, and the top of the rails there
	double tx = 1.0, tz = 0.0; // the way the line runs
	bool station = false;
	int64_t ci = 0, cj = 0; // the settlement it serves, and what kind that is
	int type = 0;
	int64_t ri = 0, rj = 0; // the road that comes to it from there
	int dir = 0;
	double gate = 0.0; // where that road crosses, in metres along the line from the middle of the platforms
	double side = 1.0; // which side the settlement is on: 1 right of the way the line runs, -1 left
};

// A length of line between two stops, about ten kilometres.
struct RailLine {
	int64_t ti = 0, tj = 0;
	int n = 0;
	std::vector<double> x, z, s; // a point every STEP metres
	std::vector<float> y; // top of the rails
	std::vector<uint8_t> bridge, tunnel;
	std::vector<float> inside; // metres to the nearest mouth of the tunnel, 0 outside
	double minx = 0.0, minz = 0.0, maxx = 0.0, maxz = 0.0;
	struct Call {
		RailStop at;
		double s = 0.0;
	};
	std::vector<Call> calls; // where it passes stations, the ends included
	RailStop a, b;
	double from = 0.0, to = 0.0; // the ends of the line proper; beyond them only the tracks of a terminus go on
	bool ends_a = false, ends_b = false; // the railway goes no further
	int64_t au = 0, av = 0, bu = 0, bv = 0; // the numbers of its two ends
	static constexpr double STEP = 6.0; // the same as roads, so that bridges and tunnels are built the same way
	static constexpr double HALF = 5.0; // half the width of the ground the tracks lie on
	static constexpr double BED = 0.75; // from the top of the rails down to that ground
};

// The points a line goes by, before it is known where the lines next to it end.
struct RailWay {
	RailStop a, b;
	std::vector<RailStop> stops;
	std::vector<double> x, z;
	int64_t au = 0, av = 0, bu = 0, bv = 0;
	bool runs = false; // false: no good way was found, and there is no line here
};

// The nearest line, as roads and motorways see it.
struct RailPoint {
	float gap = 1000.0f; // metres to its middle
	float tx = 1.0f, tz = 0.0f; // the way it runs
	bool keep = false; // the tracks of a station: no way across here
};

// How a road gets across a line.
struct RailCross {
	enum Kind { LEVEL = 0, OVER = 1, UNDER = 2 };
	int kind = LEVEL;
	double at = 0.0; // metres along the road
	double rail_s = 0.0; // metres along the line
	double x = 0.0, z = 0.0, y = 0.0; // and in the world; y is the top of the rails
	double tx = 1.0, tz = 0.0; // the way the line runs
	double grade = 0.0; // and how it climbs
	bool high = false; // the line is on a bridge of its own here
	bool gate = false; // beside a station, on the road that leads to it
	int64_t ti = 0, tj = 0; // which line
	int n = 0;
};

double rail_cost(const RailPoint &p, double dx, double dz);

} // namespace godot
