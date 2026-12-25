// The land itself: how high it is, what grows and lies on it, and the meshes made
// from it. Roads, places and sites are in world_gen.cpp and world_sites.cpp.

#include "world_gen.h"
#include "world_terrain.h"

#include "../util/noise.h"

#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <mutex>

namespace godot {

using namespace fnoise;

static inline int64_t ifloor(double v) {
	return (int64_t)std::floor(v);
}

// ---------------------------------------------------------------------------
// Terrain
// ---------------------------------------------------------------------------

void WorldGen::fields(double x, double z, Fields &f) const {
	f.cont = fbm(seed + 11, x / 26000.0, z / 26000.0, 4) + 0.12;
	f.coast = smoothstep(-0.20, -0.03, f.cont);
	f.inland = smoothstep(-0.03, 0.30, f.cont);
	double mfield = fbm(seed + 23, x / 15000.0, z / 15000.0, 3);
	f.mount = smoothstep(0.10, 0.46, mfield + 0.3 * f.inland - 0.12) * f.inland;
	f.hfield = clamp01(0.5 + 0.9 * fbm(seed + 37, x / 7000.0, z / 7000.0, 2));
	f.moist = fbm(seed + 43, x / 12000.0, z / 12000.0, 3) + 0.08;
	f.temp = fbm(seed + 47, x / 30000.0, z / 30000.0, 2);
	f.desert = smoothstep(0.16, 0.36, -f.moist) * smoothstep(-0.18, 0.10, f.temp) * (1.0 - f.mount) * f.inland;
}

double WorldGen::height_from_fields(double x, double z, const Fields &f) const {
	double hills = fbm(seed + 41, x / 1500.0, z / 1500.0, 5);
	double amp = lerp(26.0, 165.0, f.hfield * f.hfield) * hilliness * (1.0 - 0.6 * f.desert);
	double h = -80.0 * (1.0 - f.coast) + f.coast * (5.0 + 38.0 * f.inland);
	// Land rises away from the sea, so beaches stay gentle and the interior rolls.
	double rise = 0.2 + 0.8 * smoothstep(0.0, 0.5, f.inland);
	h += hills * amp * (0.25 + 0.75 * f.coast) * rise;
	// Smaller rises and dips between the big hills.
	h += fbm(seed + 44, x / 430.0, z / 430.0, 3) * lerp(5.0, 17.0, f.hfield) * hilliness * f.coast * rise * (1.0 - 0.5 * f.desert);
	if (f.mount > 0.002) {
		double r = ridged(seed + 53, x / 4200.0, z / 4200.0, 6);
		h += f.mount * (60.0 + r * 1450.0) * hilliness;
		// Crags and gullies too small for the ranges themselves.
		h += f.mount * (ridged(seed + 62, x / 210.0, z / 210.0, 4) - 0.35) * 16.0 * hilliness;
	}
	if (f.desert > 0.002) {
		double warp = perlin(seed + 72, x / 900.0, z / 900.0) * 1.6;
		double d = 1.0 - std::fabs(perlin(seed + 71, x / 260.0 + warp, z / 430.0));
		h += f.desert * d * d * 13.0;
	}
	h += fbm(seed + 61, x / 85.0, z / 85.0, 3) * (1.2 + 3.0 * f.mount) * f.coast;
	return h;
}

double WorldGen::base_height(double x, double z) const {
	Fields f;
	fields(x, z, f);
	return height_from_fields(x, z, f);
}

void WorldGen::splat(double x, double z, double h, double ny, const Fields &f, float &rock, float &sand, float &snow, float &dirt) const {
	double steep = 1.0 - ny;
	double n = perlin(seed + 91, x / 37.0, z / 37.0);
	double r = smoothstep(0.16, 0.34, steep + n * 0.04) + f.mount * smoothstep(500.0, 1100.0, h) * 0.5;
	double beach = (1.0 - smoothstep(1.6, 3.4, h + n * 0.8)) * (1.0 - smoothstep(0.05, 0.25, steep));
	double s = std::max(beach, f.desert * (1.0 - r * 0.6));
	double snowline = 900.0 - f.temp * 500.0;
	double sn = smoothstep(snowline - 90.0, snowline + 90.0, h + n * 70.0) * (1.0 - smoothstep(0.30, 0.55, steep));
	double forest_floor = smoothstep(0.05, 0.3, f.moist) * 0.35 * (0.5 + 0.5 * perlin(seed + 92, x / 60.0, z / 60.0));
	double d = clamp01(forest_floor * (1.0 - f.desert));
	rock = (float)clamp01(r);
	sand = (float)clamp01(s * (1.0 - sn));
	snow = (float)clamp01(sn);
	dirt = (float)(d * (1.0 - rock) * (1.0 - sand) * (1.0 - snow));
}

double tree_density(uint64_t seed, double x, double z, double h, double ny, const WorldGen::Fields &f, double &farm_out, double &hedge_out, double &tint_out) {
	// Farmland: a patchwork of fields with trees only along the hedgerows.
	double farm = (1.0 - smoothstep(0.22, 0.42, f.hfield)) * smoothstep(-0.2, 0.0, f.moist) * (1.0 - f.desert) * (1.0 - f.mount) * smoothstep(0.3, 0.8, f.inland);
	double rx = x * 0.906 - z * 0.423, rz = x * 0.423 + z * 0.906;
	double fx = rx / 230.0, fz = rz / 150.0;
	double cx = std::floor(fx), cz = std::floor(fz);
	double ex = std::min(fx - cx, 1.0 - (fx - cx)) * 230.0;
	double ez = std::min(fz - cz, 1.0 - (fz - cz)) * 150.0;
	double edge = std::min(ex, ez);
	tint_out = hash01(seed, (int64_t)cx, (int64_t)cz, 301);
	hedge_out = farm * (1.0 - smoothstep(2.0, 5.0, edge));
	farm_out = farm;

	double snowline = 900.0 - f.temp * 500.0;
	double base = smoothstep(-0.18, 0.22, f.moist) * (1.0 - f.desert);
	double patch = smoothstep(-0.12, 0.18, fbm(seed + 81, x / 900.0, z / 900.0, 3) + 0.3 * f.moist);
	double d = base * patch;
	d *= smoothstep(2.5, 5.0, h); // no trees on the beach
	d *= smoothstep(0.62, 0.80, ny); // or on cliffs
	d *= 1.0 - smoothstep(snowline - 260.0, snowline - 80.0, h); // tree line
	d = d * (1.0 - farm) + hedge_out * 0.9 + farm * 0.01;
	d += f.desert * 0.015;
	return clamp01(d);
}

PackedFloat32Array WorldGen::biome_at(double x, double z) const {
	Fields f;
	fields(x, z, f);
	double h = height_from_fields(x, z, f);
	double farm, hedge, tint;
	double trees = tree_density(seed, x, z, h, 1.0, f, farm, hedge, tint);
	PackedFloat32Array out;
	out.resize(10);
	float *w = out.ptrw();
	w[0] = (float)f.coast;
	w[1] = (float)f.inland;
	w[2] = (float)f.mount;
	w[3] = (float)f.hfield;
	w[4] = (float)f.moist;
	w[5] = (float)f.temp;
	w[6] = (float)f.desert;
	w[7] = (float)trees;
	w[8] = (float)farm;
	w[9] = (float)h;
	return out;
}

Dictionary WorldGen::build_chunk(int64_t lod, int64_t ix, int64_t iz, bool with_collision) {
	const int N = CHUNK_N;
	const int R = N + 3; // one extra ring of samples for normals
	double size = CHUNK_BASE * (double)(1LL << lod);
	double step = size / N;
	double ox = (double)ix * size, oz = (double)iz * size;
	double widen = lod == 0 ? 0.0 : step * 0.75;
	ensure_region(ox - step, oz - step, ox + size + step, oz + size + step);
	std::shared_lock<std::shared_mutex> lock(mtx);

	std::vector<float> hg((size_t)R * R);
	std::vector<float> rw((size_t)R * R);
	std::vector<Fields> fg((size_t)R * R);
	std::vector<uint8_t> portal((size_t)R * R, 0); // see RoadHit
	std::vector<uint8_t> inner((size_t)R * R, 0); // within the opening's width
	std::vector<uint8_t> ground((size_t)R * R, 0); // 1 grass kept short on a site, 2 dug out, 3 trodden beside paving
	for (int j = 0; j < R; j++) {
		for (int i = 0; i < R; i++) {
			double x = ox + (double)(i - 1) * step, z = oz + (double)(j - 1) * step;
			Fields &f = fg[(size_t)j * R + i];
			fields(x, z, f);
			double base = height_from_fields(x, z, f);
			RoadHit hit;
			road_query(x, z, base, widen, hit);
			hg[(size_t)j * R + i] = (float)(hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base);
			rw[(size_t)j * R + i] = (float)hit.verge;
			portal[(size_t)j * R + i] = hit.portal;
			if (hit.site && hit.site_out < (hit.site->kind == 2 ? 45.0 : 3.0)) {
				ground[(size_t)j * R + i] = hit.site->kind == 2 ? (hit.site_out < 0.5 || hit.target < base - 1.0 ? 2 : 0) : (hit.paved_out < 1.0 ? 3 : 1);
			}
			else if (hit.town) {
				ground[(size_t)j * R + i] = hit.town == 2 ? 3 : 4;
			}
			inner[(size_t)j * R + i] = hit.road && hit.dist < hit.road->half_width + TUNNEL_SIDE + 0.4;
		}
	}

	const int V = N + 1;
	int64_t vcount = (int64_t)V * V + (int64_t)V * 4;
	PackedVector3Array verts, norms;
	PackedVector2Array uvs, uv2s;
	PackedColorArray cols;
	PackedInt32Array inds;
	verts.resize(vcount);
	norms.resize(vcount);
	uvs.resize(vcount);
	uv2s.resize(vcount);
	cols.resize(vcount);
	Vector3 *vw = verts.ptrw();
	Vector3 *nw = norms.ptrw();
	Vector2 *uw = uvs.ptrw();
	Vector2 *u2w = uv2s.ptrw();
	Color *cw = cols.ptrw();
	float hmin = 1e30f, hmax = -1e30f;
	for (int j = 0; j < V; j++) {
		for (int i = 0; i < V; i++) {
			size_t g = (size_t)(j + 1) * R + (i + 1);
			float h = hg[g];
			hmin = std::min(hmin, h);
			hmax = std::max(hmax, h);
			Vector3 nrm(hg[g - 1] - hg[g + 1], (float)(2.0 * step), hg[g - R] - hg[g + R]);
			nrm.normalize();
			double x = ox + (double)i * step, z = oz + (double)j * step;
			const Fields &f = fg[g];
			float rock, sand, snow, dirt;
			splat(x, z, h, nrm.y, f, rock, sand, snow, dirt);
			double farm, hedge, tint;
			double trees = tree_density(seed, x, z, h, nrm.y, f, farm, hedge, tint);
			if (ground[g]) {
				farm = 0.0;
				trees = 0.0;
				if (ground[g] == 4) {
					rock *= 0.15f; // banks between gardens are grassed over
				} else if (ground[g] >= 2) {
					sand = snow = 0.0f;
					dirt = ground[g] == 2 ? 0.25f : 0.8f;
					rock = ground[g] == 2 ? std::max(rock, 0.72f) : 0.0f;
				}
			}
			int64_t vi = (int64_t)j * V + i;
			vw[vi] = Vector3((float)(i * step), h, (float)(j * step));
			nw[vi] = nrm;
			uw[vi] = Vector2(rw[g], (float)(farm * (0.25 + 0.75 * tint)));
			u2w[vi] = Vector2((float)clamp01(0.5 + f.moist * 1.4), (float)trees);
			cw[vi] = Color(rock, sand, snow, dirt);
		}
	}
	// The ground is left open where a road goes into a tunnel.
	auto open_quad = [&](int i, int j) {
		if (lod > 1) {
			return false;
		}
		size_t g = (size_t)(j + 1) * R + (i + 1);
		int roof = 0, near = 0;
		for (size_t c : { g, g + 1, g + R, g + R + 1 }) {
			roof += portal[c] == 2;
			near += inner[c];
		}
		return roof > 0 && roof < 4 && near > 0;
	};
	inds.resize((int64_t)N * N * 6 + (int64_t)N * 4 * 6);
	int32_t *iw = inds.ptrw();
	int64_t ii = 0;
	for (int j = 0; j < N; j++) {
		for (int i = 0; i < N; i++) {
			int32_t a = j * V + i, b = a + 1, c = a + V, d = c + 1;
			if (open_quad(i, j)) {
				for (int k = 0; k < 6; k++) {
					iw[ii++] = a;
				}
				continue;
			}
			// Alternate the diagonal so the grid has no visible grain.
			if ((i + j) & 1) {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = c;
			} else {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = a;
				iw[ii++] = d;
				iw[ii++] = c;
			}
		}
	}
	// Skirts hide the cracks between chunks of different detail.
	float skirt = (float)(step * 1.5 + 1.0);
	int32_t sbase = V * V;
	auto add_skirt = [&](int side) {
		for (int k = 0; k < V; k++) {
			int i = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int32_t src = j * V + i;
			int32_t dst = sbase + side * V + k;
			vw[dst] = vw[src] - Vector3(0.0f, skirt, 0.0f);
			nw[dst] = nw[src];
			uw[dst] = uw[src];
			u2w[dst] = u2w[src];
			cw[dst] = cw[src];
		}
		for (int k = 0; k < N; k++) {
			int i0 = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j0 = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int i1 = side == 0 ? k + 1 : (side == 1 ? N : (side == 2 ? k + 1 : 0));
			int j1 = side == 0 ? 0 : (side == 1 ? k + 1 : (side == 2 ? N : k + 1));
			int32_t a = j0 * V + i0, b = j1 * V + i1;
			int32_t c = sbase + side * V + k, d = c + 1;
			bool flip = side == 0 || side == 1;
			if (flip) {
				iw[ii++] = a;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = d;
			} else {
				iw[ii++] = a;
				iw[ii++] = b;
				iw[ii++] = c;
				iw[ii++] = b;
				iw[ii++] = d;
				iw[ii++] = c;
			}
		}
	};
	for (int side = 0; side < 4; side++) {
		add_skirt(side);
	}

	Dictionary out;
	out["size"] = size;
	out["step"] = step;
	out["origin_x"] = ox;
	out["origin_z"] = oz;
	out["min_h"] = hmin;
	out["max_h"] = hmax;
	out["vertices"] = verts;
	out["normals"] = norms;
	out["uvs"] = uvs;
	out["uv2s"] = uv2s;
	out["colors"] = cols;
	out["indices"] = inds;
	if (with_collision) {
		PackedFloat32Array heights;
		heights.resize((int64_t)V * V);
		float *hw = heights.ptrw();
		for (int j = 0; j < V; j++) {
			for (int i = 0; i < V; i++) {
				hw[j * V + i] = hg[(size_t)(j + 1) * R + (i + 1)];
			}
		}
		for (int j = 0; j < N; j++) {
			for (int i = 0; i < N; i++) {
				if (!open_quad(i, j)) {
					continue;
				}
				for (int c = 0; c < 4; c++) {
					int ci = i + (c & 1), cj = j + (c >> 1);
					if (portal[(size_t)(cj + 1) * R + (ci + 1)] == 2) {
						hw[cj * V + ci] = NAN; // the physics engine leaves a hole there
					}
				}
			}
		}
		out["heights"] = heights;
	}
	return out;
}

Dictionary WorldGen::build_scatter(int64_t lod, int64_t ix, int64_t iz) {
	Dictionary out;
	if (lod > 3) {
		return out;
	}
	double size = CHUNK_BASE * (double)(1LL << lod);
	double ox = (double)ix * size, oz = (double)iz * size;
	double spacing = lod <= 1 ? 5.0 : (lod == 2 ? 7.0 : 10.0);
	double thin = (5.0 * 5.0) / (spacing * spacing); // density correction when the grid is coarser
	ensure_region(ox, oz, ox + size, oz + size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	const int TYPES = 6; // 0 conifer, 1 broadleaf, 2 coastal, 3 dry, 4 bush, 5 rock
	std::vector<float> acc[TYPES];
	int64_t gx0 = ifloor(ox / spacing), gz0 = ifloor(oz / spacing);
	int64_t gx1 = ifloor((ox + size) / spacing), gz1 = ifloor((oz + size) / spacing);
	for (int64_t gz = gz0; gz <= gz1; gz++) {
		for (int64_t gx = gx0; gx <= gx1; gx++) {
			uint64_t hsh = hash_combine(seed, gx, gz, 500 + (uint64_t)spacing);
			double r0 = (double)(hsh & 0xffff) / 65536.0;
			double r1 = (double)((hsh >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((hsh >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((hsh >> 48) & 0xffff) / 65536.0;
			double x = ((double)gx + 0.15 + 0.7 * r0) * spacing, z = ((double)gz + 0.15 + 0.7 * r1) * spacing;
			if (x < ox || z < oz || x >= ox + size || z >= oz + size) {
				continue;
			}
			Fields f;
			fields(x, z, f);
			if (f.coast < 0.5) {
				continue;
			}
			double base = height_from_fields(x, z, f);
			if (base < 1.5) {
				continue;
			}
			double hx = base_height(x + 2.0, z), hz = base_height(x, z + 2.0);
			double nx = base - hx, nz = base - hz;
			double ny = 2.0 / std::sqrt(nx * nx + nz * nz + 4.0);
			double farm, hedge, tint;
			double dens = tree_density(seed, x, z, base, ny, f, farm, hedge, tint);
			int type = -1;
			double scale = 1.0;
			if (r2 < dens * 0.42 / thin * (lod >= 2 ? thin : 1.0)) {
				// Trees. Species follows climate and altitude.
				double snowline = 900.0 - f.temp * 500.0;
				double cold = smoothstep(snowline - 700.0, snowline - 300.0, base) + smoothstep(0.05, -0.25, f.temp) * 0.6;
				double pick = hash01(seed, gx, gz, 510);
				if (f.desert > 0.4) {
					type = 3;
				} else if (base < 14.0 && f.temp > 0.02 && f.inland < 0.55 && pick < 0.7) {
					type = 2;
				} else if (pick < clamp01(cold + 0.12)) {
					type = 0;
				} else {
					type = 1;
				}
				scale = 0.75 + 0.6 * r3;
			} else if (lod <= 1) {
				double grass_land = (1.0 - f.desert) * smoothstep(0.6, 0.8, ny);
				if (r3 < 0.035 * grass_land + hedge * 0.5 + f.desert * 0.03) {
					type = 4;
					scale = 0.6 + 0.9 * r0;
				} else if (r3 > 0.985 - 0.05 * f.mount - (1.0 - ny) * 0.25) {
					type = 5;
					scale = 0.5 + 1.8 * r1 * r1;
				}
			}
			if (type < 0) {
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, 0.0, hit);
			if (hit.site && (hit.site_out < (type <= 3 ? 9.0 : 4.0) || (hit.site->kind == 2 && type != 5 && hit.target < base - 1.0))) {
				continue;
			}
			if (hit.town >= 2 || (hit.town && (type <= 3 || type == 5))) {
				continue; // in a settlement trees are planted (town_builder.gd)
			}
			const bool above = hit.inside > 26.0; // high over a tunnel, where the road does not matter
			if (!above && (hit.junction || (hit.weight > 0.55 && !hit.site) || (hit.road && hit.dist < hit.road->half_width + (type <= 3 ? 5.5 : 3.0)))) {
				continue;
			}
			if (hit.road && hit.extra > 0.5 && hit.dist < hit.road->half_width + 1.6 + hit.extra + 9.0) {
				continue; // building ground
			}
			double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
			std::vector<float> &v = acc[type];
			v.push_back((float)(x - ox));
			v.push_back((float)h);
			v.push_back((float)(z - oz));
			v.push_back((float)scale);
			v.push_back((float)(r1 * 6.2831853));
		}
	}
	for (int t = 0; t < TYPES; t++) {
		PackedFloat32Array arr;
		arr.resize((int64_t)acc[t].size());
		if (!acc[t].empty()) {
			memcpy(arr.ptrw(), acc[t].data(), acc[t].size() * sizeof(float));
		}
		out[t] = arr;
	}
	return out;
}

PackedFloat32Array WorldGen::build_grass(int64_t gx, int64_t gz, double cell_size, double spacing) {
	double ox = (double)gx * cell_size, oz = (double)gz * cell_size;
	ensure_region(ox, oz, ox + cell_size, oz + cell_size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	int n = std::max(1, (int)std::round(cell_size / spacing));
	std::vector<float> acc;
	acc.reserve((size_t)n * n * 16);
	for (int j = 0; j < n; j++) {
		for (int i = 0; i < n; i++) {
			int64_t wx = gx * n + i, wz = gz * n + j;
			uint64_t hsh = hash_combine(seed, wx, wz, 600);
			double r0 = (double)(hsh & 0xffff) / 65536.0;
			double r1 = (double)((hsh >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((hsh >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((hsh >> 48) & 0xffff) / 65536.0;
			double x = ox + ((double)i + r0) * spacing, z = oz + ((double)j + r1) * spacing;
			Fields f;
			fields(x, z, f);
			double base = height_from_fields(x, z, f);
			if (base < 1.8) {
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, 0.0, hit);
			if (hit.junction || (hit.road && hit.dist < hit.road->half_width + 0.75 + 0.45 * r3)) {
				continue;
			}
			if (hit.road && hit.extra > 0.5 && hit.built >= 2 && hit.built <= 3 && hit.dist < hit.road->half_width + 1.6 + hit.extra + 1.0) {
				continue; // paved and trodden ground in towns
			}
			if (hit.town >= 2) {
				continue;
			}
			const bool on_site = (hit.site && hit.site_out < 3.0) || hit.town;
			if (hit.site && (hit.paved_out < 0.35 + 0.4 * r3 || (hit.site->kind == 2 && (hit.site_out < 1.0 || hit.target < base - 1.0)))) {
				continue;
			}
			double h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
			double hx = base_height(x + 1.0, z), hz = base_height(x, z + 1.0);
			double nx = base - hx, nz = base - hz;
			double ny = 1.0 / std::sqrt(nx * nx + nz * nz + 1.0);
			float rock, sand, snow, dirt;
			splat(x, z, h, ny, f, rock, sand, snow, dirt);
			// Rock carries no grass once it is mostly rock, rather than a thin scatter of tufts.
			double rock_free = 1.0 - clamp01(((double)rock - 0.22) / 0.33);
			double sand_free = 1.0 - clamp01((double)sand);
			// The ground looks fully white well before the snow share reaches one, so grass stops early.
			double snow_free = 1.0 - clamp01(((double)snow - 0.04) / 0.2);
			double cover = rock_free * (0.08 + 0.92 * sand_free * std::sqrt(sand_free)) * snow_free * (1.0 - dirt * 0.5);
			if (r2 > cover) {
				continue;
			}
			double farm, hedge, tint;
			tree_density(seed, x, z, h, ny, f, farm, hedge, tint);
			bool crop = farm > 0.5 && tint > 0.45 && hedge < 0.05 && !on_site;
			double height = crop ? 0.85 + 0.1 * r3 : (0.35 + 0.5 * r3) * (0.7 + 0.6 * clamp01(0.5 + f.moist));
			if (on_site) {
				height *= 0.45; // mown
			}
			double width = crop ? 0.9 : 0.8 + 0.7 * r2;
			double rot = r1 * 6.2831853;
			double c = std::cos(rot) * width, s = std::sin(rot) * width;
			// MultiMesh layout: a 3x4 transform, then four custom values.
			float t[16] = {
				(float)c, 0.0f, (float)s, (float)(x - ox),
				0.0f, (float)height, 0.0f, (float)h,
				(float)-s, 0.0f, (float)c, (float)(z - oz),
				(float)(clamp01(0.5 + f.moist * 1.4) * (0.12 + 0.88 * sand_free)), crop ? (float)(0.5 + 0.5 * tint) : 0.0f, (float)r3, (float)hit.verge
			};
			acc.insert(acc.end(), t, t + 16);
		}
	}
	PackedFloat32Array arr;
	arr.resize((int64_t)acc.size());
	if (!acc.empty()) {
		memcpy(arr.ptrw(), acc.data(), acc.size() * sizeof(float));
	}
	return arr;
}

} // namespace godot
