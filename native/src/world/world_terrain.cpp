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
	land->fields(x, z, f);
}

double WorldGen::height_from_fields(double x, double z, const Fields &f, Land::Water *water) const {
	return land->height(x, z, f, water);
}

double WorldGen::base_height(double x, double z) const {
	return land->height(x, z);
}

double WorldGen::water_level_at(double x, double z) const {
	return land->water_level(x, z, land->height(x, z));
}

double WorldGen::river_gap(double x, double z) const {
	Land::Water w;
	land->water(x, z, w);
	return w.gap;
}

Array WorldGen::rivers_near(double minx, double minz, double maxx, double maxz) const {
	std::vector<std::shared_ptr<const Land::Reach>> found;
	land->reaches(minx, minz, maxx, maxz, found);
	Array out;
	for (const auto &r : found) {
		PackedFloat64Array points;
		PackedFloat32Array falls;
		points.resize((int64_t)r->line.size() * 4);
		falls.resize((int64_t)r->line.size());
		double *p = points.ptrw();
		float *w = falls.ptrw();
		for (const auto &q : r->line) {
			*p++ = q.x;
			*p++ = q.level;
			*p++ = q.z;
			*p++ = q.half;
			*w++ = q.fall;
		}
		Dictionary d;
		d["points"] = points;
		d["falls"] = falls;
		d["into_lake"] = r->into_lake;
		out.push_back(d);
	}
	return out;
}

void WorldGen::splat(double x, double z, double h, double ny, const Fields &f, float &rock, float &sand, float &snow, float &dirt) const {
	double steep = 1.0 - ny;
	double n = perlin(seed + 91, x / 37.0, z / 37.0);
	// Banks of sand low by the water may stand steeper than grass does before bare rock shows.
	const double low = 0.14 * (1.0 - smoothstep(2.0, 5.0, h));
	double r = smoothstep(0.16 + low, 0.34 + low, steep + n * 0.04) + f.mount * smoothstep(500.0, 1100.0, h) * 0.5;
	// Sand by the water, its upper edge wandering in and out of the grass behind it.
	double beach = h < 4.0 ? (1.0 - smoothstep(1.25, 2.3, h + n * 0.7 + 0.5 * perlin(seed + 93, x / 11.0, z / 11.0))) * (1.0 - smoothstep(0.12, 0.34, steep)) : 0.0;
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
	// From 7 km away a road is too small to see, and making them all for the horizon takes long.
	const bool with_roads = lod < 5;
	if (with_roads) {
		ensure_region(ox - step, oz - step, ox + size + step, oz + size + step);
	}
	std::shared_lock<std::shared_mutex> lock(mtx);

	std::vector<float> hg((size_t)R * R);
	std::vector<float> hg_base((size_t)R * R); // the same before roads shaped it
	std::vector<float> rw((size_t)R * R);
	std::vector<Fields> fg((size_t)R * R);
	std::vector<float> above((size_t)R * R); // metres over the nearest water
	std::vector<Opening> mouths((size_t)R * R);
	std::vector<uint8_t> ground((size_t)R * R, 0); // 1 grass kept short on a site, 2 dug out, 3 trodden beside paving
	for (int j = 0; j < R; j++) {
		for (int i = 0; i < R; i++) {
			double x = ox + (double)(i - 1) * step, z = oz + (double)(j - 1) * step;
			Fields &f = fg[(size_t)j * R + i];
			Land::Water water;
			double base;
			if (step < 48.0) {
				land->fields(x, z, f);
				base = land->height(x, z, f, &water);
				if (step > 3.0 && water.gap < std::min(step * 0.8, 10.0)) {
					base = std::min(base, water.level - 0.7); // or a river would come and go between the samples
				}
				float over = (float)(base - Land::SEA);
				if (water.gap < 40.0) {
					over = std::min(over, (float)(base - water.level) + (float)smoothstep(10.0, 40.0, water.gap) * 6.0f);
				}
				if (water.lake > -1e8) {
					over = std::min(over, (float)(base - water.lake));
				}
				above[(size_t)j * R + i] = over;
			} else {
				base = land->height_coarse(x, z, step, f);
				above[(size_t)j * R + i] = (float)(base - Land::SEA);
			}
			hg_base[(size_t)j * R + i] = (float)base;
			if (!with_roads) {
				hg[(size_t)j * R + i] = (float)base;
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, widen, hit);
			hg[(size_t)j * R + i] = (float)(hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base);
			rw[(size_t)j * R + i] = (float)hit.verge;
			mouths[(size_t)j * R + i] = Opening(hit);
			if (hit.site && hit.site_out < (hit.site->kind == 2 ? 45.0 : 3.0)) {
				ground[(size_t)j * R + i] = hit.site->kind == 2 ? (hit.site_out < 0.5 || hit.target < base - 1.0 ? 2 : 0) : (hit.paved_out < 1.0 ? 3 : 1);
			}
			else if (hit.town) {
				ground[(size_t)j * R + i] = hit.town == 2 ? 3 : 4;
			}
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
	PackedByteArray kinds; // for the shader: height over water (0 at 1 m below, 1 at 5 m above), red rock country, dunes, sea cliffs
	kinds.resize(vcount * 4);
	uint8_t *kw = kinds.ptrw();
	auto byte = [](double v) { return (uint8_t)(clamp01(v) * 255.0 + 0.5); };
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
				} else if (ground[g] == 3 && sand > 0.4f) {
					dirt = 0.12f; // trodden sand is still sand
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
			kw[vi * 4] = byte((h - hg_base[g] + above[g] + 1.0) / 6.0);
			kw[vi * 4 + 1] = byte(f.mesa);
			kw[vi * 4 + 2] = byte(f.dune);
			kw[vi * 4 + 3] = byte(f.cliff * (1.0 - smoothstep(0.03, 0.08, f.cont)));
		}
	}
	// The ground is left open where a road goes into a tunnel.
	auto open_quad = [&](int i, int j) {
		if (lod > 1) {
			return false;
		}
		size_t g = (size_t)(j + 1) * R + (i + 1);
		return left_open(mouths[g], mouths[g + 1], mouths[g + R], mouths[g + R + 1]);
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
	// Skirts hide the cracks between chunks of different detail. Over a tunnel they are too short to
	// reach down into it, and there is none across its open mouth, from the roof down to the road.
	float skirt = (float)(step * 1.5 + 1.0);
	int32_t sbase = V * V;
	auto add_skirt = [&](int side) {
		for (int k = 0; k < V; k++) {
			int i = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int32_t src = j * V + i;
			int32_t dst = sbase + side * V + k;
			const bool roof = lod <= 1 && mouths[(size_t)(j + 1) * R + (i + 1)].portal == 2;
			vw[dst] = vw[src] - Vector3(0.0f, roof ? std::min(skirt, 1.0f) : skirt, 0.0f);
			nw[dst] = nw[src];
			uw[dst] = uw[src];
			u2w[dst] = u2w[src];
			cw[dst] = cw[src];
			std::copy_n(kw + src * 4, 4, kw + dst * 4);
		}
		for (int k = 0; k < N; k++) {
			int i0 = side == 0 ? k : (side == 1 ? N : (side == 2 ? k : 0));
			int j0 = side == 0 ? 0 : (side == 1 ? k : (side == 2 ? N : k));
			int i1 = side == 0 ? k + 1 : (side == 1 ? N : (side == 2 ? k + 1 : 0));
			int j1 = side == 0 ? 0 : (side == 1 ? k + 1 : (side == 2 ? N : k + 1));
			int32_t a = j0 * V + i0, b = j1 * V + i1;
			int32_t c = sbase + side * V + k, d = c + 1;
			bool flip = side == 0 || side == 1;
			const bool roof0 = mouths[(size_t)(j0 + 1) * R + (i0 + 1)].portal == 2, roof1 = mouths[(size_t)(j1 + 1) * R + (i1 + 1)].portal == 2;
			if (roof0 != roof1 && open_quad(std::min(i0, N - 1), std::min(j0, N - 1))) {
				for (int n = 0; n < 6; n++) {
					iw[ii++] = a;
				}
			} else if (flip) {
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

	// The same ground in fewer pieces, for looking at from afar: two by two squares become one wherever
	// that changes neither the shape nor the colour, and nothing runs through (a road, a bank, a field's edge).
	const int M = N / 2;
	std::vector<uint8_t> plain((size_t)M * M, 0);
	{
		const float bend = (float)(step * 0.1);
		auto like = [&](int32_t mid, int32_t p, int32_t q) {
			const float off = vw[mid].y - 0.5f * (vw[p].y + vw[q].y);
			if (off > bend || off < -bend || std::fabs(uw[mid].y - uw[p].y) > 0.01f || std::fabs(uw[mid].y - uw[q].y) > 0.01f) {
				return false;
			}
			if (nw[mid].dot((nw[p] + nw[q]).normalized()) < 0.997f || std::fabs(u2w[mid].y - 0.5f * (u2w[p].y + u2w[q].y)) > 0.15f) {
				return false;
			}
			const Color c = (cw[p] + cw[q]) * 0.5f, m = cw[mid];
			return std::fabs(m.r - c.r) < 0.08f && std::fabs(m.g - c.g) < 0.08f && std::fabs(m.b - c.b) < 0.08f && std::fabs(m.a - c.a) < 0.08f;
		};
		for (int bj = 0; bj < M; bj++) {
			for (int bi = 0; bi < M; bi++) {
				bool good = true;
				int dry = 0, deep = 0;
				for (int k = 0; k < 9 && good; k++) {
					const int32_t v = (bj * 2 + k / 3) * V + bi * 2 + k % 3;
					const float over = (float)kw[v * 4] / 255.0f * 6.0f - 1.0f;
					dry += over > 0.6f;
					deep += over < -0.6f;
					good = uw[v].x < 0.02f;
				}
				good = good && (dry == 9 || deep == 9) && !open_quad(bi * 2, bj * 2) && !open_quad(bi * 2 + 1, bj * 2) && !open_quad(bi * 2, bj * 2 + 1) && !open_quad(bi * 2 + 1, bj * 2 + 1);
				const int32_t a = bj * 2 * V + bi * 2, b = a + 2, c = a + 2 * V, d = c + 2;
				good = good && like(a + 1, a, b) && like(c + 1, c, d) && like(a + V, a, c) && like(b + V, b, d) && like(a + V + 1, a, d) && like(a + V + 1, b, c);
				plain[(size_t)bj * M + bi] = good;
			}
		}
	}
	std::vector<int32_t> thin;
	thin.reserve((size_t)ii);
	auto rough_at = [&](int bi, int bj) { return bi >= 0 && bj >= 0 && bi < M && bj < M && !plain[(size_t)bj * M + bi]; };
	for (int bj = 0; bj < M; bj++) {
		for (int bi = 0; bi < M; bi++) {
			if (!plain[(size_t)bj * M + bi]) {
				for (int j = bj * 2; j < bj * 2 + 2; j++) {
					const int32_t *from = iw + ((int64_t)j * N + bi * 2) * 6;
					if (!open_quad(bi * 2, j)) {
						thin.insert(thin.end(), from, from + 6);
					}
					if (!open_quad(bi * 2 + 1, j)) {
						thin.insert(thin.end(), from + 6, from + 12);
					}
				}
				continue;
			}
			// Beside smaller squares their corners are taken in too, so that no crack opens between.
			const int32_t a = bj * 2 * V + bi * 2, b = a + 2, c = a + 2 * V, d = c + 2, mid = a + V + 1;
			int32_t ring[9];
			int many = 0;
			ring[many++] = a;
			if (rough_at(bi, bj - 1)) {
				ring[many++] = a + 1;
			}
			ring[many++] = b;
			if (rough_at(bi + 1, bj)) {
				ring[many++] = b + V;
			}
			ring[many++] = d;
			if (rough_at(bi, bj + 1)) {
				ring[many++] = c + 1;
			}
			ring[many++] = c;
			if (rough_at(bi - 1, bj)) {
				ring[many++] = a + V;
			}
			if (many == 4) {
				if ((bi + bj) & 1) {
					thin.insert(thin.end(), { a, b, c, b, d, c });
				} else {
					thin.insert(thin.end(), { a, b, d, a, d, c });
				}
				continue;
			}
			ring[many] = a;
			for (int k = 0; k < many; k++) {
				thin.insert(thin.end(), { mid, ring[k], ring[k + 1] });
			}
		}
	}
	const int32_t *hem = iw + (int64_t)N * N * 6;
	for (int side = 0; side < 4; side++) {
		for (int k = 0; k < N; k += 2) {
			const int32_t *from = hem + ((int64_t)side * N + k) * 6;
			const int bi = side == 1 ? M - 1 : (side == 3 ? 0 : k / 2), bj = side == 0 ? 0 : (side == 2 ? M - 1 : k / 2);
			if (!plain[(size_t)bj * M + bi]) {
				thin.insert(thin.end(), from, from + 12);
				continue;
			}
			// One long piece: whatever pointed at the middle points at the far end.
			const int i1 = side == 1 ? N : (side == 3 ? 0 : k + 1), j1 = side == 0 ? 0 : (side == 2 ? N : k + 1);
			const int32_t top = j1 * V + i1, low = sbase + side * V + k + 1;
			const int32_t top_on = side == 0 || side == 2 ? top + 1 : top + V;
			for (int n = 0; n < 6; n++) {
				thin.push_back(from[n] == top ? top_on : (from[n] == low ? low + 1 : from[n]));
			}
		}
	}
	PackedInt32Array thin_out;
	thin_out.resize((int64_t)thin.size());
	memcpy(thin_out.ptrw(), thin.data(), thin.size() * sizeof(int32_t));

	Dictionary out;
	if (lod <= 3) {
		// What casts the shadow of the land: squares twice as wide, lying just under it so that it never shades itself.
		PackedVector3Array under;
		PackedInt32Array faces;
		under.resize((int64_t)(M + 1) * (M + 1));
		Vector3 *dw = under.ptrw();
		for (int j = 0; j <= M; j++) {
			for (int i = 0; i <= M; i++) {
				float low = 1e30f;
				for (int b = -1; b <= 1; b++) {
					for (int a = -1; a <= 1; a++) {
						low = std::min(low, hg[(size_t)(j * 2 + b + 1) * R + (i * 2 + a + 1)]);
					}
				}
				dw[j * (M + 1) + i] = Vector3((float)(i * 2 * step), low, (float)(j * 2 * step));
			}
		}
		for (int j = 0; j < M; j++) {
			for (int i = 0; i < M; i++) {
				if (open_quad(i * 2, j * 2) || open_quad(i * 2 + 1, j * 2) || open_quad(i * 2, j * 2 + 1) || open_quad(i * 2 + 1, j * 2 + 1)) {
					continue;
				}
				const int32_t a = j * (M + 1) + i, b = a + 1, c = a + M + 1, d = c + 1;
				for (int32_t v : { a, b, d, a, d, c }) {
					faces.push_back(v);
				}
			}
		}
		out["shade_vertices"] = under;
		out["shade_indices"] = faces;
	}
	out["indices_far"] = thin_out;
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
	out["kinds"] = kinds;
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
					if (mouths[(size_t)(cj + 1) * R + (ci + 1)].portal == 2) {
						hw[cj * V + ci] = NAN; // the physics engine leaves a hole there
					}
				}
			}
		}
		out["heights"] = heights;
	}
	return out;
}

WorldGen::Opening::Opening(const RoadHit &hit) :
		road(hit.road), along((float)hit.along), portal(hit.portal), inner(hit.road && hit.dist < hit.road->half_width + TUNNEL_SIDE + 0.4) {
}

// Between the road before a mouth and the roof behind it. Not along the sides of the roof, nor beside another
// road that passes over it.
bool WorldGen::left_open(const Opening &a, const Opening &b, const Opening &c, const Opening &d) {
	const Opening *corner[4] = { &a, &b, &c, &d };
	if (!(a.inner || b.inner || c.inner || d.inner)) {
		return false;
	}
	for (const Opening *roof : corner) {
		for (const Opening *before : corner) {
			if (roof->portal == 2 && before->portal == 1 && roof->road == before->road && std::fabs(roof->along - before->along) < 4.0f) {
				return true;
			}
		}
	}
	return false;
}

WorldGen::DrawnGround::DrawnGround(const WorldGen &g, double ox, double oz, double size) :
		gen(g), i0(ifloor(ox / 2.0)), j0(ifloor(oz / 2.0)), across((int)std::ceil(size / 2.0) + 2) {
	heights.assign((size_t)across * across, NAN);
	mouths.resize((size_t)across * across);
}

// The finished height at one corner, worked out when it is first asked for.
double WorldGen::DrawnGround::point(int64_t i, int64_t j) {
	int64_t a = std::clamp<int64_t>(i - i0, 0, across - 1), b = std::clamp<int64_t>(j - j0, 0, across - 1);
	float &h = heights[(size_t)(b * across + a)];
	if (std::isnan(h)) {
		double x = (double)(i0 + a) * 2.0, z = (double)(j0 + b) * 2.0;
		Fields f;
		gen.fields(x, z, f);
		double base = gen.height_from_fields(x, z, f);
		RoadHit hit;
		gen.road_query(x, z, base, 0.0, hit);
		h = (float)(hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base);
		mouths[(size_t)(b * across + a)] = Opening(hit);
	}
	return h;
}

// Height and upright share of the triangle under a place; the triangles lie as in build_chunk.
double WorldGen::DrawnGround::at(double x, double z, double &ny) {
	int64_t i = ifloor(x / 2.0), j = ifloor(z / 2.0);
	double u = x / 2.0 - (double)i, v = z / 2.0 - (double)j;
	double a = point(i, j), b = point(i + 1, j), c = point(i, j + 1), d = point(i + 1, j + 1);
	double du, dv, h; // rise over the whole square
	if ((i + j) & 1) {
		const bool first = u + v < 1.0;
		du = first ? b - a : d - c;
		dv = first ? c - a : d - b;
		h = first ? a + du * u + dv * v : d - du * (1.0 - u) - dv * (1.0 - v);
	} else {
		const bool first = u > v;
		du = first ? b - a : d - c;
		dv = first ? d - b : c - a;
		h = a + du * u + dv * v;
	}
	ny = 2.0 / std::sqrt(du * du + dv * dv + 4.0);
	const int64_t p = std::clamp<int64_t>(i - i0, 0, across - 2), q = std::clamp<int64_t>(j - j0, 0, across - 2);
	const size_t m = (size_t)(q * across + p);
	if (left_open(mouths[m], mouths[m + 1], mouths[m + across], mouths[m + across + 1])) {
		ny = 0.0;
	}
	return h;
}

PackedFloat32Array WorldGen::build_grass(int64_t gx, int64_t gz, double cell_size, double spacing) {
	double ox = (double)gx * cell_size, oz = (double)gz * cell_size;
	ensure_region(ox, oz, ox + cell_size, oz + cell_size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	int n = std::max(1, (int)std::round(cell_size / spacing));
	std::vector<float> acc;
	acc.reserve((size_t)n * n * 16);
	DrawnGround drawn(*this, ox, oz, cell_size);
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
			Land::Water water;
			double base = height_from_fields(x, z, f, &water);
			if (base < 1.8 || water.gap < 0.2 || base < water.lake + 0.1) {
				continue;
			}
			RoadHit hit;
			road_query(x, z, base, 0.0, hit);
			if (hit.junction || (hit.road && hit.dist < hit.road->firm() + 0.75 + 0.45 * r3)) {
				continue;
			}
			if (hit.road && hit.extra > 0.5 && hit.built >= 2 && hit.built <= 3 && hit.dist < hit.road->firm() + 1.6 + hit.extra + 1.0) {
				continue; // paved and trodden ground in towns
			}
			if (hit.town >= 2) {
				continue;
			}
			const bool on_site = (hit.site && hit.site_out < 3.0) || hit.town;
			if (hit.site && (hit.paved_out < 0.35 + 0.4 * r3 || (hit.site->kind == 2 && (hit.site_out < 1.0 || hit.target < base - 1.0)))) {
				continue;
			}
			double ny;
			double h = drawn.at(x, z, ny);
			if (ny <= 0.0) {
				continue; // the mouth of a tunnel
			}
			if (hit.weight <= 0.0) {
				double nx = base - base_height(x + 1.0, z), nz = base - base_height(x, z + 1.0);
				ny = std::min(ny, 1.0 / std::sqrt(nx * nx + nz * nz + 1.0));
			}
			float rock, sand, snow, dirt;
			splat(x, z, h, ny, f, rock, sand, snow, dirt);
			// Rock carries no grass once it is mostly rock, rather than a thin scatter of tufts.
			double rock_free = 1.0 - clamp01(((double)rock - 0.22) / 0.33);
			double sand_free = 1.0 - clamp01((double)sand);
			// The ground looks fully white well before the snow share reaches one, so grass stops early.
			double snow_free = 1.0 - clamp01(((double)snow - 0.04) / 0.2);
			double cover = rock_free * (0.08 + 0.92 * sand_free * std::sqrt(sand_free)) * snow_free * (1.0 - dirt * 0.5);
			// Marram grass holds the low dunes behind a beach, in clumps.
			const bool marram = h > 1.0 && h < 3.6 && sand > 0.15f && f.desert < 0.3 && perlin(seed + 94, x / 9.0, z / 9.0) + 0.4 * smoothstep(1.2, 2.4, h) > 0.22;
			if (marram) {
				cover = std::max(cover, 0.5 * snow_free);
			}
			if (r2 > cover) {
				continue;
			}
			double farm, hedge, tint;
			double dens = tree_density(seed, x, z, h, ny, f, farm, hedge, tint);
			Crop use = crop_of(tint);
			bool crop = farm > 0.5 && use >= CROP_WHEAT && use <= CROP_PLOUGHED && hedge < 0.05 && !on_site;
			if (!crop && r2 > cover * (1.0 - 0.6 * dens * (1.0 - farm))) {
				continue; // thin in the shade of a wood
			}
			double height = crop ? (use == CROP_MAIZE ? 2.0 : use == CROP_RAPE ? 1.15 : use == CROP_WHEAT ? 0.85 : 0.5) * (0.95 + 0.12 * r3) : (0.35 + 0.5 * r3) * (0.7 + 0.6 * clamp01(0.5 + f.moist));
			if (on_site) {
				height *= 0.45; // mown
			} else if (marram) {
				height = 0.6 + 0.4 * r3;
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
