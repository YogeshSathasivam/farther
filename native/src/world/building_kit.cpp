#include "building_kit.h"

#include <algorithm>

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <cstring>
#include <unordered_map>

namespace godot {

using namespace kit;

static void raise(Site &s, int use) {
	s.use = use;
	switch (use) {
		case U_HOUSE: build_house(s, false, false); break;
		case U_SEMI: build_house(s, true, false); break;
		case U_FARMHOUSE: build_house(s, false, true); break;
		case U_TERRACE: build_terrace(s); break;
		case U_FLATS: build_flats(s); break;
		case U_SHOP: build_shop(s); break;
		case U_OFFICE: build_office(s); break;
		case U_TOWER: build_tower(s); break;
		case U_SCHOOL: build_school(s); break;
		case U_CHURCH: build_church(s); break;
		case U_HOSPITAL: build_hospital(s); break;
		case U_STATION: build_station(s); break;
		case U_HOTEL: build_hotel(s); break;
		case U_HALL: build_hall(s); break;
		case U_STADIUM: build_stadium(s); break;
		case U_FACTORY: build_factory(s); break;
		case U_WAREHOUSE: build_warehouse(s); break;
		case U_BARN: build_barn(s); break;
		case U_PARK: build_park(s); break;
		case U_SQUARE: build_square(s); break;
		case U_CAR_PARK: build_car_park(s); break;
		case U_FUEL: build_fuel(s); break;
		case U_BUS_STOP: build_bus_stop(s); break;
		case U_BUS_DEPOT: build_bus_depot(s); break;
		case U_TAXI_RANK: build_taxi_rank(s); break;
		case U_DEPOT: build_depot(s); break;
		case U_PARKING: build_parking(s); break;
		case U_CAFE: build_cafe(s); break;
		case U_SERVICES: build_services(s); break;
		case U_LODGE: build_lodge(s); break;
		case U_PITS: build_pits(s); break;
		case U_SHED: build_shed(s); break;
		case U_PLATFORMS: build_platforms(s); break;
	}
}

static Ref<ArrayMesh> add_surface(Ref<ArrayMesh> mesh, const Mesher &m) {
	if (m.idx.empty()) {
		return mesh;
	}
	int64_t n = m.pos.size();
	PackedVector3Array pos, nrm;
	PackedVector2Array uv, uv2;
	PackedColorArray col;
	PackedByteArray cus;
	PackedInt32Array idx;
	pos.resize(n);
	nrm.resize(n);
	uv.resize(n);
	uv2.resize(n);
	col.resize(n);
	cus.resize(n * 4);
	idx.resize(m.idx.size());
	std::memcpy(pos.ptrw(), m.pos.data(), n * sizeof(Vector3));
	std::memcpy(nrm.ptrw(), m.nrm.data(), n * sizeof(Vector3));
	std::memcpy(uv.ptrw(), m.uv.data(), n * sizeof(Vector2));
	std::memcpy(uv2.ptrw(), m.uv2.data(), n * sizeof(Vector2));
	std::memcpy(cus.ptrw(), m.cus.data(), n * 4);
	std::memcpy(idx.ptrw(), m.idx.data(), m.idx.size() * sizeof(int32_t));
	Color *c = col.ptrw();
	for (int64_t i = 0; i < n; i++) {
		const uint8_t *b = &m.col[i * 4];
		c[i] = Color(b[0] / 255.0f, b[1] / 255.0f, b[2] / 255.0f, b[3] / 255.0f);
	}
	Array a;
	a.resize(Mesh::ARRAY_MAX);
	a[Mesh::ARRAY_VERTEX] = pos;
	a[Mesh::ARRAY_NORMAL] = nrm;
	a[Mesh::ARRAY_TEX_UV] = uv;
	a[Mesh::ARRAY_TEX_UV2] = uv2;
	a[Mesh::ARRAY_COLOR] = col;
	a[Mesh::ARRAY_CUSTOM0] = cus;
	a[Mesh::ARRAY_INDEX] = idx;
	if (mesh.is_null()) {
		mesh.instantiate();
	}
	BitField<Mesh::ArrayFormat> flags((uint64_t)Mesh::ARRAY_CUSTOM_RGBA8_UNORM << Mesh::ARRAY_FORMAT_CUSTOM0_SHIFT);
	mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, a, TypedArray<Array>(), Dictionary(), flags);
	return mesh;
}

// Places and normals only.
static Ref<ArrayMesh> shadow_mesh(const Mesher &m) {
	Ref<ArrayMesh> mesh;
	if (m.idx.empty()) {
		return mesh;
	}
	PackedVector3Array pos, nrm;
	PackedInt32Array idx;
	pos.resize(m.pos.size());
	nrm.resize(m.nrm.size());
	idx.resize(m.idx.size());
	std::memcpy(pos.ptrw(), m.pos.data(), m.pos.size() * sizeof(Vector3));
	std::memcpy(nrm.ptrw(), m.nrm.data(), m.nrm.size() * sizeof(Vector3));
	std::memcpy(idx.ptrw(), m.idx.data(), m.idx.size() * sizeof(int32_t));
	Array a;
	a.resize(Mesh::ARRAY_MAX);
	a[Mesh::ARRAY_VERTEX] = pos;
	a[Mesh::ARRAY_NORMAL] = nrm;
	a[Mesh::ARRAY_INDEX] = idx;
	mesh.instantiate();
	mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, a);
	return mesh;
}

static PackedFloat32Array floats(const std::vector<float> &v) {
	PackedFloat32Array a;
	a.resize(v.size());
	if (!v.empty()) {
		std::memcpy(a.ptrw(), v.data(), v.size() * sizeof(float));
	}
	return a;
}

// The benches with nothing solid on them or right before them.
static std::vector<float> free_benches(const Out &o) {
	std::vector<float> list;
	for (size_t i = 0; i + 3 < o.benches.size(); i += 4) {
		const float *b = &o.benches[i];
		bool ok = true;
		for (size_t k = 0; k + 6 < o.boxes.size() && ok; k += 7) {
			const float *x = &o.boxes[k];
			float dx = b[0] - x[0], dz = b[2] - x[2];
			if (dx * dx + dz * dz < 0.04f || x[1] + x[5] * 0.5f < b[1] + 0.3f || x[1] - x[5] * 0.5f > b[1] + 1.8f) {
				continue; // its own box, or one that is too low or too high to matter
			}
			for (float ahead : { 0.0f, 0.75f }) {
				float px = dx + std::sin(b[3]) * ahead, pz = dz + std::cos(b[3]) * ahead;
				float c = std::cos(x[3]), s = std::sin(x[3]);
				float room = ahead > 0.0f ? 0.25f : 0.05f;
				if (std::fabs(px * c - pz * s) < x[4] * 0.5f + room && std::fabs(px * s + pz * c) < x[6] * 0.5f + room) {
					ok = false;
				}
			}
		}
		if (ok) {
			list.insert(list.end(), b, b + 4);
		}
	}
	return list;
}

Dictionary kit_pack(const Out &o);
Dictionary kit_pack(const Out &o) {
	Dictionary d;
	d["solid"] = add_surface(Ref<ArrayMesh>(), o.solid);
	d["loose"] = add_surface(Ref<ArrayMesh>(), o.loose);
	d["cut"] = add_surface(Ref<ArrayMesh>(), o.cut);
	d["glass"] = add_surface(Ref<ArrayMesh>(), o.glass);
	d["boxes"] = floats(o.boxes);
	d["doors"] = floats(o.doors);
	d["benches"] = floats(free_benches(o));
	d["lights"] = floats(o.lights);
	d["props"] = floats(o.props);
	d["trees"] = floats(o.trees);
	d["cars"] = floats(o.cars);
	d["drives"] = floats(o.drives);
	PackedVector3Array faces;
	faces.resize(o.faces.size());
	if (!o.faces.empty()) {
		std::memcpy(faces.ptrw(), o.faces.data(), o.faces.size() * sizeof(Vector3));
	}
	d["faces"] = faces;
	d["dice"] = (int64_t)o.dice;
	d["tris"] = (int64_t)(o.solid.triangles() + o.loose.triangles() + o.cut.triangles() + o.glass.triangles());
	d["verts"] = (int64_t)(o.solid.pos.size() + o.loose.pos.size() + o.cut.pos.size() + o.glass.pos.size());
	return d;
}

struct Marks { // how much there was before a lot was built
	size_t solid, loose, cut, glass, boxes, doors, benches, props, trees, cars, faces;
	explicit Marks(const Out &o) :
			solid(o.solid.pos.size()), loose(o.loose.pos.size()), cut(o.cut.pos.size()), glass(o.glass.pos.size()), boxes(o.boxes.size()), doors(o.doors.size()),
			benches(o.benches.size()), props(o.props.size()), trees(o.trees.size()), cars(o.cars.size()), faces(o.faces.size()) {}
};

// Lets whatever stands or lies before a building follow the ground down or up to the pavement: paving, garden walls,
// hedges, benches, tables. High up nothing moves, so that a post grows longer and a balcony stays where it is; and
// of the building itself only the foot of its front does.
static void drape(Site &s, const Marks &from) {
	Out &o = s.out;
	const float back = s.d * 0.5f - 11.4f;
	auto moved = [&](const Vector3 &p) {
		Vector3 q = p - s.f.o;
		float n = q.dot(s.f.n), v = q.dot(s.f.up);
		if ((n < back && !s.kerbside) || n < s.face - 0.01f || v > 2.4f || (n < s.face + 0.065f && v > 0.06f)) {
			return 0.0f;
		}
		float t = std::fmax((v - 1.3f) / 1.1f, 0.0f);
		return s.lie(q.dot(s.f.r), n) * (1.0f - t * t * (3.0f - 2.0f * t));
	};
	auto points = [&](std::vector<Vector3> &list, size_t start) {
		size_t skip = 0;
		for (size_t i = start; i < list.size(); i++) {
			if (&list == &s.m.pos) {
				while (skip < s.settled.size() && i >= s.settled[skip].second) {
					skip++;
				}
				if (skip < s.settled.size() && i >= s.settled[skip].first) {
					i = s.settled[skip].second - 1;
					continue;
				}
			}
			list[i] += s.f.up * moved(list[i]);
		}
	};
	points(o.solid.pos, from.solid);
	points(o.loose.pos, from.loose);
	points(o.cut.pos, from.cut);
	points(o.glass.pos, from.glass);
	points(o.faces, from.faces);
	for (size_t i = from.boxes; i + 6 < o.boxes.size(); i += 7) {
		float *b = &o.boxes[i];
		float low = moved(Vector3(b[0], b[1] - b[5] * 0.5f, b[2])), high = moved(Vector3(b[0], b[1] + b[5] * 0.5f, b[2]));
		b[1] += (low + high) * 0.5f;
		b[5] = std::fmax(b[5] + high - low, 0.05f);
	}
	auto things = [&](std::vector<float> &list, size_t start, size_t each, size_t x) {
		for (size_t i = start; i + each <= list.size(); i += each) {
			list[i + x + 1] += moved(Vector3(list[i + x], list[i + x + 1], list[i + x + 2]));
		}
	};
	things(o.doors, from.doors, 4, 0);
	things(o.benches, from.benches, 4, 0);
	things(o.props, from.props, 6, 1);
	things(o.trees, from.trees, 5, 0);
	things(o.cars, from.cars, 6, 0);
}

static void add_lot(Out &out, const Dictionary &lot, int style, int lod, const Frame &f) {
	uint64_t seed = (uint64_t)(int64_t)lot.get("seed", 0);
	Site s(out, f, (float)(double)lot.get("w", 12.0), (float)(double)lot.get("d", 16.0), lod, ((style % 6) + 6) % 6, seed * 0x9E3779B97F4A7C15ull + 12345);
	s.left = lot.get("left", false);
	s.right = lot.get("right", false);
	PackedFloat32Array extra = lot.get("extra", PackedFloat32Array());
	s.extra.assign(extra.ptr(), extra.ptr() + extra.size());
	s.foot = (float)(double)lot.get("foot", 0.0);
	s.fl = (float)(double)lot.get("front_l", 0.0);
	s.fr = (float)(double)lot.get("front_r", 0.0);
	s.fm = (float)(double)lot.get("front_m", (s.fl + s.fr) * 0.5f);
	if (lod < 2) {
		PackedFloat32Array lay = lot.get("lay", PackedFloat32Array());
		s.lay.assign(lay.ptr(), lay.ptr() + lay.size());
	}
	const Marks before(out);
	size_t first = out.boxes.size();
	int use = (int)lot.get("use", 0), district = (int)lot.get("district", 0);
	s.use = use;
	s.district = district;
	s.kerbside = use == U_BUS_STOP || use == U_TAXI_RANK;
	if (lod < 2 && district >= 2 && district <= 4 && use != U_PARK && use != U_HOUSE && use != U_SEMI && use != U_SQUARE && use != U_BUS_STOP && use != U_TAXI_RANK) {
		// In the middle of a town the ground is paved from the street to the yard behind.
		s.paving(-s.w * 0.5f - 0.3f, -s.d * 0.5f - 0.3f, s.w * 0.5f + 0.3f, s.d * 0.5f + (s.slopes() ? 0.5f : 1.5f), 0.015f, Paint(PAVING, Color(0.82f, 0.86f, 0.92f)));
	}
	raise(s, use);
	if (s.slopes()) {
		drape(s, before);
	}
	out.faces.insert(out.faces.end(), s.laid.begin(), s.laid.end());
	out.dice = out.dice * 31 + s.rng.s;
	if (s.foot > 0.0f) {
		// Stone under the walls, down to wherever the ground falls to.
		for (size_t i = first; i + 6 < out.boxes.size(); i += 7) {
			float *b = &out.boxes[i];
			if (b[4] < 2.0f || b[6] < 2.0f || b[1] - b[5] * 0.5f > 0.5f + f.o.y) {
				continue;
			}
			Frame w = Frame{ Vector3(b[0], f.o.y, b[2]), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) }.spun(b[3]);
			s.m.box(w, -b[4] * 0.5f - 0.06f, -s.foot, -b[6] * 0.5f - 0.06f, b[4] * 0.5f + 0.06f, 0.12f, b[6] * 0.5f + 0.06f, Paint(s.style == 3 ? RUBBLE_WARM : RUBBLE), OPEN, 0.7f, 1.0f);
		}
	}
}

// Where the wheels of parked cars stand: front left, front right, rear left, rear right. See TownPieces.stand().
static const float HALF_TRACK = 0.79f, HALF_BASE = 1.35f;
static const int FEET = 12; // four wheels of a middling car, then of the largest and of a small one, which must find the same plane

static void wheel_places(const float *c, Vector3 *w) {
	const Vector3 nose(std::sin(c[3]), 0, std::cos(c[3])), right(-nose.z, 0, nose.x);
	for (int k = 0; k < FEET; k++) {
		const float base = k < 4 ? HALF_BASE : k < 8 ? 1.66f : 1.22f, track = k < 4 ? HALF_TRACK : k < 8 ? 0.95f : 0.72f;
		w[k] = Vector3(c[0], c[1], c[2]) + nose * (k % 4 < 2 ? base : -base) + right * (k % 2 ? track : -track);
	}
}

PackedVector3Array BuildingKit::wheels_of(const PackedFloat32Array &cars) const {
	PackedVector3Array a;
	a.resize(cars.size() / 6 * FEET);
	for (int64_t i = 0; i + 5 < cars.size(); i += 6) {
		wheel_places(cars.ptr() + i, a.ptrw() + i / 6 * FEET);
	}
	return a;
}

// The highest thing to stand on near the height of each point, or -1e9.
// Only of the triangles from one place in the list of corners to another.
static void tops(const Mesher &m, size_t from, size_t to, const PackedVector3Array &at, PackedFloat32Array &best) {
	if (at.is_empty() || from >= to) {
		return;
	}
	// Points sorted into squares of eight metres, so that a triangle looks at few of them.
	std::unordered_map<int64_t, std::vector<int>> by;
	auto key = [](float x, float z) { return ((int64_t)(int32_t)std::floor(x / 8.0f) << 32) ^ (uint32_t)(int32_t)std::floor(z / 8.0f); };
	for (int64_t i = 0; i < at.size(); i++) {
		by[key(at[i].x, at[i].z)].push_back((int)i);
	}
	float *b = best.ptrw();
	for (size_t t = from; t + 2 < to; t += 3) {
		if (m.nrm[m.idx[t]].y < 0.7f) {
			continue;
		}
		const Vector3 &p = m.pos[m.idx[t]], &q = m.pos[m.idx[t + 1]], &r = m.pos[m.idx[t + 2]];
		const float x0 = std::fmin(p.x, std::fmin(q.x, r.x)), x1 = std::fmax(p.x, std::fmax(q.x, r.x)), z0 = std::fmin(p.z, std::fmin(q.z, r.z)), z1 = std::fmax(p.z, std::fmax(q.z, r.z));
		const float det = (q.z - r.z) * (p.x - r.x) + (r.x - q.x) * (p.z - r.z);
		if (std::fabs(det) < 1e-7f) {
			continue;
		}
		for (float gx = std::floor(x0 / 8.0f); gx <= std::floor(x1 / 8.0f); gx += 1.0f) {
			for (float gz = std::floor(z0 / 8.0f); gz <= std::floor(z1 / 8.0f); gz += 1.0f) {
				auto it = by.find(key(gx * 8.0f + 4.0f, gz * 8.0f + 4.0f));
				if (it == by.end()) {
					continue;
				}
				for (int i : it->second) {
					const Vector3 &c = at[i];
					const float u = ((q.z - r.z) * (c.x - r.x) + (r.x - q.x) * (c.z - r.z)) / det, v = ((r.z - p.z) * (c.x - r.x) + (p.x - r.x) * (c.z - r.z)) / det;
					if (u < -1e-4f || v < -1e-4f || u + v > 1.0001f) {
						continue;
					}
					const float y = p.y * u + q.y * v + r.y * (1.0f - u - v);
					if (y > b[i] && y < c.y + 1.6f && y > c.y - 1.5f) {
						b[i] = y;
					}
				}
			}
		}
	}
}

Dictionary BuildingKit::build(const Dictionary &lot, int style, int lod) const {
	Out out;
	Frame f{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	add_lot(out, lot, style, lod, f);
	return kit_pack(out);
}

// Where the triangles of a lot are in the solid and the loose mesh, and whether it brought parked cars of its own.
struct CarLot {
	int64_t lot;
	bool cars;
	size_t solid0, solid1, loose0, loose1;
};

static void raise_all(Out &out, const Array &lots, double ox, double oz, int lod, std::vector<CarLot> *list = nullptr) {
	const Frame level{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	for (int64_t i = 0; i < lots.size(); i++) {
		Dictionary lot = lots[i];
		Frame f = level.spun((float)(double)lot.get("yaw", 0.0));
		f.o = Vector3((float)((double)lot["x"] - ox), (float)(double)lot.get("y", 0.0), (float)((double)lot["z"] - oz));
		const size_t cars = out.cars.size(), solid = out.solid.idx.size(), loose = out.loose.idx.size();
		add_lot(out, lot, (int)lot.get("style", 0), lod, f);
		if (list) {
			list->push_back({ i, out.cars.size() > cars, solid, out.solid.idx.size(), loose, out.loose.idx.size() });
		}
	}
}

Dictionary BuildingKit::build_all(const Array &lots, const Array &streets, double ox, double oz, int lod, int shadow_lod, const PackedFloat32Array &parked) const {
	Out out;
	const Frame level{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	std::vector<CarLot> yards;
	raise_all(out, lots, ox, oz, lod, &yards);
	out.cars.insert(out.cars.end(), parked.ptr(), parked.ptr() + parked.size());
	// Only lots with parked cars matter below: their own, or places laid out by the town, as on a car park.
	yards.erase(std::remove_if(yards.begin(), yards.end(), [&](const CarLot &y) {
		if (y.cars) {
			return false;
		}
		const Dictionary lot = lots[y.lot];
		const double x = (double)lot["x"] - ox, z = (double)lot["z"] - oz, far = ((double)lot.get("w", 12.0) + (double)lot.get("d", 16.0)) * 0.5 + 3.0;
		for (int64_t i = 0; i + 5 < parked.size(); i += 6) {
			if (std::fabs(parked[i] - x) < far && std::fabs(parked[i + 2] - z) < far) {
				return false;
			}
		}
		return true;
	}), yards.end());
	for (int64_t i = 0; i < streets.size(); i++) {
		Dictionary d = streets[i];
		StreetSide st;
		PackedVector3Array kerb = d["kerb"], away = d["away"]; // already round (ox, oz)
		if (kerb.size() < 2 || away.size() != kerb.size()) {
			continue;
		}
		st.kerb.assign(kerb.ptr(), kerb.ptr() + kerb.size());
		st.away.assign(away.ptr(), away.ptr() + away.size());
		st.s0 = (float)(double)d.get("s0", 0.0);
		st.pave = (float)(double)d.get("pave", 2.0);
		st.district = (int)d.get("district", 0);
		st.side = (int)d.get("side", 1);
		st.length = (float)(double)d.get("length", 1e9);
		st.seed = (uint64_t)(int64_t)d.get("seed", 0);
		PackedFloat32Array clear = d.get("clear", PackedFloat32Array());
		st.clear.assign(clear.ptr(), clear.ptr() + clear.size());
		PackedFloat32Array view = d.get("view", PackedFloat32Array());
		st.view.assign(view.ptr(), view.ptr() + view.size());
		Site s(out, level, 0, 0, lod, (((int)d.get("style", 0) % 6) + 6) % 6, st.seed, true);
		furnish_street(s, st);
	}
	Dictionary d = kit_pack(out);
	if (lod < 2) {
		const PackedVector3Array wheels = wheels_of(d["cars"]);
		d["wheels"] = wheels;
		PackedFloat32Array best;
		best.resize(wheels.size());
		best.fill(-1e9f);
		// From near and far the same: small things that are only built near may lie or stand there as well.
		Out close;
		if (lod > 0 && !yards.empty()) {
			Array some;
			for (const CarLot &y : yards) {
				some.push_back(lots[y.lot]);
			}
			yards.clear();
			raise_all(close, some, ox, oz, 0, &yards);
		}
		const Out &seen = lod > 0 ? close : out;
		for (const CarLot &y : yards) {
			tops(seen.solid, y.solid0, y.solid1, wheels, best);
			tops(seen.loose, y.loose0, y.loose1, wheels, best);
		}
		d["tops"] = best;
		// The same buildings one step plainer, to throw the shadows of these: a small part of the work.
		Out plain;
		plain.unseen = true;
		raise_all(plain, lots, ox, oz, std::max(lod + 1, shadow_lod));
		d["shadow"] = shadow_mesh(plain.solid);
	}
	return d;
}

Ref<ArrayMesh> BuildingKit::prop_mesh(int kind) const {
	Mesher m, c;
	m.seed = c.seed = 1;
	kit::prop_mesh(m, c, kind);
	return add_surface(add_surface(Ref<ArrayMesh>(), m), c);
}

PackedVector4Array BuildingKit::window_table() const {
	PackedVector4Array a;
	for (const Window &k : WINDOWS) {
		a.push_back(Vector4(k.w, k.h, k.sill, k.depth));
		a.push_back(Vector4(k.cols, k.rows, k.bar, k.frame));
		a.push_back(Vector4(k.room, k.lit, k.curtain, k.blind));
		a.push_back(Vector4(k.spandrel, k.tint, k.kind, k.spare));
	}
	return a;
}

PackedStringArray BuildingKit::use_names() const {
	PackedStringArray a;
	for (const char *n : USE_NAMES) {
		a.push_back(n);
	}
	return a;
}

void BuildingKit::_bind_methods() {
	ClassDB::bind_method(D_METHOD("build", "lot", "style", "lod"), &BuildingKit::build);
	ClassDB::bind_method(D_METHOD("build_all", "lots", "streets", "ox", "oz", "lod", "shadow_lod", "parked"), &BuildingKit::build_all, DEFVAL(0), DEFVAL(PackedFloat32Array()));
	ClassDB::bind_method(D_METHOD("wheels_of", "cars"), &BuildingKit::wheels_of);
	ClassDB::bind_method(D_METHOD("build_track", "line", "i0", "i1", "lod", "ox", "oz", "roads"), &BuildingKit::build_track);
	ClassDB::bind_method(D_METHOD("build_crossing_part", "part", "length"), &BuildingKit::build_crossing_part);
	ClassDB::bind_method(D_METHOD("build_rail_car", "kind", "load", "lod"), &BuildingKit::build_rail_car);
	ClassDB::bind_method(D_METHOD("prop_mesh", "kind"), &BuildingKit::prop_mesh);
	ClassDB::bind_method(D_METHOD("window_table"), &BuildingKit::window_table);
	ClassDB::bind_method(D_METHOD("use_names"), &BuildingKit::use_names);
}

} // namespace godot
