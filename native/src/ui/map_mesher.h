// Turns roads, railways, rivers, blocks and buildings into meshes for the maps.
// Lines are sent as a centre line and a way to push it apart, so the shader can give them
// any width at any zoom and soften their edges to the pixel. Works on any thread and keeps nothing.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class MapMesher : public RefCounted {
	GDCLASS(MapMesher, RefCounted)

public:
	// What a line is. The colours and widths for each are in map_painter.gd, in the same order.
	enum LineClass {
		MOTORWAY = 0,
		SLIP = 1,
		MAIN = 2,
		SECOND = 3,
		STREET = 4,
		YARD = 5,
		TRACK = 6,
		RAIL = 7,
		RIVER = 8,
		MEDIAN = 9,
		CENTRE = 10,
		PAVEMENT = 11,
		BUILT_UP = 12,
		RUNWAY = 13,
	};

	static Dictionary build(const Dictionary &d, double ox, double oz, double tolerance, bool detail);
	static Array ribbon(const PackedFloat64Array &points, double ox, double oz, double tolerance, double half_width, int64_t cls);

protected:
	static void _bind_methods();

private:
	struct P {
		double x, z;
		double s = 0.0; // metres from the start, where that has to be exact
	};
	struct Lines {
		std::vector<float> v; // x, z, push x, push z, across, beyond, half width, along, class, pattern
		std::vector<int32_t> idx;
		bool empty() const { return idx.empty(); }
	};
	struct Faces {
		std::vector<float> v; // x, y, z, nx, ny, nz, u, v, half w, half d, class, tone
		std::vector<int32_t> idx;
		bool empty() const { return idx.empty(); }
	};
	static void simplify(const std::vector<P> &in, double tolerance, std::vector<P> &out);
	static void line(Lines &to, const std::vector<P> &pts, double half_width, int cls, int pattern, bool cap_a, bool cap_b, double along);
	static void dot(Lines &to, double x, double z, double radius, int cls);
	static void polygon(Faces &to, std::vector<P> pts, int cls);
	static void box(Faces &to, double x, double z, double yaw, double w, double d, double h, int cls, double tone);
	static void flat(Faces &to, double x, double z, double yaw, double w, double d, int cls);
	static Array arrays(const Lines &l);
	static Array arrays(const Faces &f);
};

} // namespace godot
