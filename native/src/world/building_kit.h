// Buildings, gardens and street furniture as meshes. Everything is a pure function of what is handed in,
// so it may be called from any thread.
#pragma once

#include "kit_parts.h"

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector4_array.hpp>

namespace godot {

class BuildingKit : public RefCounted {
	GDCLASS(BuildingKit, RefCounted)

public:
	// One building: lot {w, d, use, seed, left, right, extra}, in the middle of its own lot, facing +z.
	Dictionary build(const Dictionary &lot, int style, int lod) const;
	// Everything that stands in a piece of town. lots: {x, z, y, yaw, w, d, use, seed, style, left, right, extra};
	// streets: {kerb, away, s0, pave, district, side, length, clear, seed, style}; all placed round (ox, oz).
	Dictionary build_all(const Array &lots, const Array &streets, double ox, double oz, int lod, int shadow_lod = 0, const PackedFloat32Array &parked = PackedFloat32Array()) const;
	PackedVector3Array wheels_of(const PackedFloat32Array &cars) const; // four to a car
	// Railways (kit_rail.cpp).
	Dictionary build_track(const Dictionary &line, int i0, int i1, int lod, double ox, double oz, const PackedFloat32Array &roads) const;
	Dictionary build_crossing_part(int part, double length) const;
	Dictionary build_rail_car(int kind, int load, int lod) const; // kit_trains.cpp
	Ref<ArrayMesh> prop_mesh(int kind) const; // surface 0 solid, 1 see-through if it has any
	PackedVector4Array window_table() const; // for the shader: four of them for each kind of window
	PackedStringArray use_names() const;

protected:
	static void _bind_methods();
};

} // namespace godot
