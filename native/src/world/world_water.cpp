// The meshes of rivers and lakes, one square of the land at a time.

#include "world_gen.h"

#include "../util/noise.h"

#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

using namespace fnoise;

// The water in a square Land::TILE across. near: rivers and lakes with their true
// shores; otherwise only lakes, roughly, for the far distance. Colour says which way the
// water runs (r, g), how fast it drops (b), and what it is (a: 0 river, 0.5 lake; the sea is 1).
// UV is metres from the middle of a river and half its width.
Dictionary WorldGen::build_water(int64_t ix, int64_t iz, bool near) const {
	const double size = Land::TILE, ox = (double)ix * size, oz = (double)iz * size;
	std::vector<Vector3> verts;
	std::vector<Vector2> uvs;
	std::vector<Color> cols;
	std::vector<int32_t> inds;
	auto quad = [&](int32_t a, int32_t b, int32_t c, int32_t d) { // a b on the near edge, c d beyond
		inds.insert(inds.end(), { a, b, c, b, d, c });
	};
	if (near) {
		std::vector<std::shared_ptr<const Land::Reach>> found;
		land->reaches(ox, oz, ox + size, oz + size, found);
		for (const auto &r : found) {
			const auto &line = r->line;
			const auto &mid = line[line.size() / 2];
			if (mid.x < ox || mid.z < oz || mid.x >= ox + size || mid.z >= oz + size) {
				continue; // the square with its middle draws it
			}
			const int32_t base = (int32_t)verts.size();
			for (size_t k = 0; k < line.size(); k++) {
				const auto &p = line[k], &p0 = line[k > 0 ? k - 1 : 0], &p1 = line[std::min(k + 1, line.size() - 1)];
				double tx = p1.x - p0.x, tz = p1.z - p0.z;
				const double tl = std::sqrt(tx * tx + tz * tz) + 1e-9;
				tx /= tl;
				tz /= tl;
				// The surface runs on under the banks, so that no gap shows where the land is drawn roughly.
				const double wide = p.half + 11.0;
				// Where it meets the sea a river takes on the sea's look and sinks gently under its surface.
			const double tidal = 1.0 - smoothstep(0.15, 1.1, (double)p.level);
			const double across[5] = { -wide, -p.half, 0.0, p.half, wide };
				for (double a : across) {
					verts.push_back(Vector3((float)(p.x - tz * a - ox), (float)(p.level - 0.45 * tidal), (float)(p.z + tx * a - oz)));
					uvs.push_back(Vector2((float)a, p.half));
					cols.push_back(Color((float)(tx * 0.5 + 0.5), (float)(tz * 0.5 + 0.5), (float)clamp01(p.fall * 12.0), (float)tidal));
				}
			}
			for (int32_t k = 0; k + 1 < (int32_t)line.size(); k++) {
				for (int32_t a = 0; a < 4; a++) {
					const int32_t v = base + k * 5 + a;
					quad(v, v + 5, v + 1, v + 6);
				}
			}
		}
	}
	const int level = near ? 0 : 1;
	const int n = near ? Land::CELLS : Land::CELLS / 4;
	const double step = size / n;
	for (int j = 0; j < n; j++) {
		for (int i = 0; i < n;) {
			const double h = land->lake_square(level, ix * n + i, iz * n + j);
			int e = i + 1;
			if (h < -1e8) {
				i = e;
				continue;
			}
			while (e < n && land->lake_square(level, ix * n + e, iz * n + j) == h) {
				e++;
			}
			const int32_t v = (int32_t)verts.size();
			for (int c = 0; c < 4; c++) {
				verts.push_back(Vector3((float)(((c & 1) ? e : i) * step), (float)h, (float)((j + (c >> 1)) * step)));
				uvs.push_back(Vector2(0.0f, 1000.0f));
				cols.push_back(Color(0.5f, 0.5f, 0.0f, 0.5f));
			}
			quad(v, v + 1, v + 2, v + 3);
			i = e;
		}
	}
	Dictionary out;
	if (inds.empty()) {
		return out;
	}
	PackedVector3Array pv, pn;
	PackedVector2Array pu;
	PackedColorArray pc;
	PackedInt32Array pi;
	pv.resize((int64_t)verts.size());
	pn.resize((int64_t)verts.size());
	pu.resize((int64_t)verts.size());
	pc.resize((int64_t)verts.size());
	pi.resize((int64_t)inds.size());
	std::copy(verts.begin(), verts.end(), pv.ptrw());
	std::fill_n(pn.ptrw(), verts.size(), Vector3(0.0f, 1.0f, 0.0f));
	std::copy(uvs.begin(), uvs.end(), pu.ptrw());
	std::copy(cols.begin(), cols.end(), pc.ptrw());
	std::copy(inds.begin(), inds.end(), pi.ptrw());
	out["vertices"] = pv;
	out["normals"] = pn;
	out["uvs"] = pu;
	out["colors"] = pc;
	out["indices"] = pi;
	return out;
}

} // namespace godot
