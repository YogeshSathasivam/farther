// A length of railway for trains to run on: quick to ask for a place on it, and to put a whole train there.
#pragma once

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <vector>

namespace godot {

class RailPath : public RefCounted {
	GDCLASS(RailPath, RefCounted)

public:
	std::vector<double> x, y, z, s; // s grows along the line and may begin below 0
	double from = 0.0, to = 0.0; // where the line itself begins and ends
	bool ends_a = false, ends_b = false;

	double begins() const { return s.empty() ? 0.0 : s.front(); }
	double finishes() const { return s.empty() ? 0.0 : s.back(); }
	// How far right of the middle of the line a train is that runs up the line (dir 1) or down it (-1).
	double lane(double at, int dir) const;
	// A place on the track, with the way the line runs: x, y, z, tx, ty, tz in the world's own metres.
	void spot(double at, int dir, double (&out)[6]) const;
	Transform3D pose(double at, int dir, double half, double ox, double oz) const;
	// Puts the cars of a train in their places. offsets: metres from the middle of the train to the middle of each,
	// forwards; halves: from there to its bogies.
	void place(const Array &cars, const PackedFloat32Array &offsets, const PackedFloat32Array &halves, double at, int dir, double ox, double oz) const;
	double nearest(double px, double pz) const; // metres along the line
	double gap(double px, double pz) const; // and to it

protected:
	static void _bind_methods();

private:
	size_t find(double at) const;
};

} // namespace godot
