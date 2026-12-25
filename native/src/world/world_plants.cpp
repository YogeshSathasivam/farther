// What grows where: the kinds of wood, the fields and their crops, hedges and
// undergrowth, and the lists of plants and stones the game draws.
// Like everything in the generator it depends only on the seed and the place.

#include "world_gen.h"
#include "world_terrain.h"

#include "../util/noise.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <map>
#include <mutex>

namespace godot {

using namespace fnoise;

static inline int64_t ifloor(double v) {
	return (int64_t)std::floor(v);
}

// The same order as TreeBuilder.KINDS.
enum Kind { FIR, BROADLEAF, PINE, ACACIA, BIRCH, OLIVE, CYPRESS, PALM, POPLAR, SNAG, TREES,
	BUSH = TREES, WILLOW, FERN, HEATHER, REED, GORSE, LOG, STUMP, VINE, KINDS };

// ---------------------------------------------------------------------------
// Fields and woods
// ---------------------------------------------------------------------------

// A patchwork of fields. Their edges wander a little, and some neighbours have been joined into one.
Plot plot_at(uint64_t seed, double x, double z) {
	double bx = x + perlin(seed + 311, x / 420.0, z / 420.0) * 34.0;
	double bz = z + perlin(seed + 312, x / 420.0, z / 420.0) * 34.0;
	Plot p;
	p.u = bx * 0.906 - bz * 0.423;
	p.v = bx * 0.423 + bz * 0.906;
	double fx = p.u / 230.0, fz = p.v / 150.0;
	int64_t cx = ifloor(fx), cz = ifloor(fz);
	double ax = (fx - (double)cx) * 230.0, az = (fz - (double)cz) * 150.0;
	// Pairs of fields along one row are sometimes a single large one.
	auto joined = [&](int64_t c) { return (c & 1) == 0 && hash01(seed, c, cz, 302) < 0.35; };
	double left = ax, right = 230.0 - ax;
	if (joined(cx)) {
		right += 230.0;
	} else if (joined(cx - 1)) {
		left += 230.0;
		cx -= 1;
	}
	p.edge = std::min(std::min(left, right), std::min(az, 150.0 - az));
	p.tint = hash01(seed, cx, cz, 301);
	return p;
}

double tree_density(uint64_t seed, double x, double z, double h, double ny, const WorldGen::Fields &f, double &farm_out, double &hedge_out, double &tint_out) {
	// Farmland: fields with trees only along the hedgerows.
	double farm = (1.0 - smoothstep(0.22, 0.42, f.hfield)) * smoothstep(-0.2, 0.0, f.moist) * (1.0 - f.desert) * (1.0 - f.mount) * smoothstep(0.3, 0.8, f.inland);
	double edge = 1e9;
	tint_out = 0.0;
	if (farm > 0.0) {
		Plot p = plot_at(seed, x, z);
		edge = p.edge;
		tint_out = p.tint;
	}
	hedge_out = farm * (1.0 - smoothstep(2.0, 5.0, edge));
	farm_out = farm;

	double snowline = 900.0 - f.temp * 500.0;
	double base = smoothstep(-0.18, 0.22, f.moist) * (1.0 - f.desert);
	// Dry warm hills carry a thin open wood.
	base = std::max(base, 0.22 * smoothstep(0.02, 0.2, f.temp) * (1.0 - f.desert));
	double patch = smoothstep(-0.12, 0.18, fbm(seed + 81, x / 900.0, z / 900.0, 3) + 0.3 * f.moist);
	// A place is wooded or it is open; what lies between is the wood's edge.
	double d = smoothstep(0.1, 0.55, base * patch);
	if (d > 0.01) {
		// Glades, and trees standing closer or further apart.
		double glade = perlin(seed + 83, x / 105.0, z / 105.0) + 0.4 * perlin(seed + 84, x / 41.0, z / 41.0);
		d *= 1.0 - 0.9 * smoothstep(0.34, 0.5, glade);
		d *= 0.85 + 0.35 * perlin(seed + 85, x / 260.0, z / 260.0);
	}
	d *= smoothstep(2.5, 5.0, h); // no trees on the beach
	d *= smoothstep(0.62, 0.80, ny); // or on cliffs
	d *= 1.0 - smoothstep(snowline - 260.0, snowline - 80.0, h); // tree line
	d = d * (1.0 - farm) + hedge_out * 0.16 + farm * 0.006;
	d += f.desert * 0.015;
	return clamp01(d);
}

// How much of each kind of tree belongs here. Woods are mostly of one or two kinds,
// and which ones changes over a kilometre or two.
static void wood_mix(uint64_t seed, double x, double z, double h, const WorldGen::Fields &f, double water, double farm, double *w) {
	double snowline = 900.0 - f.temp * 500.0;
	double cold = clamp01(smoothstep(snowline - 700.0, snowline - 300.0, h) + smoothstep(0.05, -0.25, f.temp) * 0.7);
	double warm = smoothstep(0.03, 0.2, f.temp) * (1.0 - cold);
	double dry = 1.0 - smoothstep(-0.12, 0.1, f.moist);
	double low = 1.0 - smoothstep(14.0, 40.0, h);
	double shore = low * (1.0 - smoothstep(0.35, 0.7, f.inland));
	double n1 = fbm(seed + 86, x / 1900.0, z / 1900.0, 2), n2 = perlin(seed + 87, x / 640.0, z / 640.0), n3 = perlin(seed + 88, x / 1300.0, z / 1300.0);
	double mild = (1.0 - cold) * (1.0 - warm * dry);
	for (int k = 0; k < TREES; k++) {
		w[k] = 0.0;
	}
	w[FIR] = cold * (0.9 + n3) + mild * smoothstep(0.02, 0.3, n1) * 0.9;
	w[PINE] = (0.1 + 0.9 * dry) * (0.45 + n3 * 1.2) * (1.0 - 0.6 * cold) + shore * 0.5 + warm * dry * 0.35;
	w[BROADLEAF] = mild * (0.75 - n1 * 1.6);
	w[BIRCH] = (0.2 + 0.25 * cold) * (1.0 - warm) + smoothstep(0.16, 0.4, n2) * (1.0 - warm) * 0.9 + (water < 30.0 ? 0.35 * (1.0 - warm) : 0.0);
	w[OLIVE] = warm * dry * (0.7 - n3);
	w[CYPRESS] = warm * dry * (0.4 + n2 * 0.8);
	w[PALM] = warm * shore * 0.9 + f.desert * (water < 60.0 ? 2.5 : 0.0);
	w[ACACIA] = f.desert * 1.4 + warm * dry * smoothstep(0.1, 0.35, n1) * 0.4;
	w[POPLAR] = mild * farm * 0.35 + (water < 25.0 ? 0.2 * mild : 0.0);
	double sum = 0.0;
	for (int k = 0; k < TREES; k++) {
		if (f.desert > 0.4 && k != ACACIA && k != PALM) {
			w[k] *= 0.04;
		}
		// The strongest kind takes most of the ground, so that a wood has a character.
		w[k] = std::max(w[k], 0.0);
		w[k] = w[k] * w[k] * w[k];
		sum += w[k];
	}
	if (sum <= 1e-9) {
		w[f.desert > 0.4 ? ACACIA : BROADLEAF] = sum = 1.0;
	}
	for (int k = 0; k < TREES; k++) {
		w[k] = w[k] / sum * 0.985;
	}
	w[SNAG] = 0.015;
}

String WorldGen::wood_at(double x, double z) const {
	static const char *NAMES[TREES] = { "spruce", "oak and beech", "pine", "acacia", "birch", "olive", "cypress", "palm", "poplar", "dead" };
	Fields f;
	fields(x, z, f);
	Land::Water water;
	double h = height_from_fields(x, z, f, &water);
	double farm, hedge, tint, w[TREES];
	if (tree_density(seed, x, z, h, 1.0, f, farm, hedge, tint) < 0.25) {
		return String();
	}
	wood_mix(seed, x, z, h, f, water.gap, farm, w);
	return String(NAMES[std::max_element(w, w + TREES) - w]);
}

String WorldGen::crop_at(double x, double z) const {
	static const char *NAMES[] = { "pasture", "wheat", "rape", "maize", "ploughed", "vines", "orchard" };
	Fields f;
	fields(x, z, f);
	double farm, hedge, tint;
	tree_density(seed, x, z, height_from_fields(x, z, f), 1.0, f, farm, hedge, tint);
	return farm > 0.5 ? String(NAMES[crop_of(tint)]) : String();
}

// ---------------------------------------------------------------------------
// The lists
// ---------------------------------------------------------------------------

struct Plant {
	int kind; // KINDS and up: a stone
	float x, y, z, scale, turn;
	uint64_t dice;
};

// Is this spot free of roads, junctions, building ground and sites? Gives the finished height too.
bool WorldGen::plant_room(double x, double z, double base, double room, bool tree, bool stone, double &h) const {
	RoadHit hit;
	road_query(x, z, base, 0.0, hit);
	if (hit.site && (hit.site_out < (tree ? 9.0 : 4.0) || (hit.site->kind == 2 && !stone && hit.target < base - 1.0))) {
		return false;
	}
	if (hit.town >= 2 || (hit.town && (tree || stone))) {
		return false; // in a settlement trees are planted (towns.gd)
	}
	if (tree && hit.road && hit.road->kind >= 2) {
		room += hit.road->kind == 2 ? 8.0 : 4.0; // a clear verge beside a motorway, so that its signs can be seen
	}
	const bool above = hit.inside > 26.0; // high over a tunnel, where the road does not matter
	if (!above && (hit.junction || (hit.weight > 0.55 && !hit.site && room > 1.5) || (hit.road && hit.dist < hit.road->firm() + room))) {
		return false;
	}
	if (hit.road && hit.extra > 0.5 && hit.dist < hit.road->firm() + 1.6 + hit.extra + (room > 1.5 ? 9.0 : 3.0)) {
		return false; // building ground
	}
	h = hit.weight > 0.0 ? lerp(base, hit.target, hit.weight) : base;
	return true;
}

void WorldGen::plants_in(int lod, int64_t ix, int64_t iz, std::vector<Plant> &out) {
	const double size = CHUNK_BASE * (double)(1LL << lod);
	const double ox = (double)ix * size, oz = (double)iz * size;
	ensure_region(ox, oz, ox + size, oz + size);
	std::shared_lock<std::shared_mutex> lock(mtx);
	// Further away a share of the same trees stands for all of them, so that none
	// changes its place when the ground changes to a coarser piece.
	const double keep = lod <= 1 ? 1.0 : (lod == 2 ? 0.5 : 0.25);
	const double fuller = lod <= 1 ? 1.0 : (lod == 2 ? 1.12 : 1.3);
	const double SPACING = 5.0;
	int64_t gx1 = ifloor((ox + size) / SPACING), gz1 = ifloor((oz + size) / SPACING);
	for (int64_t gz = ifloor(oz / SPACING); gz <= gz1; gz++) {
		for (int64_t gx = ifloor(ox / SPACING); gx <= gx1; gx++) {
			uint64_t dice = hash_combine(seed, gx, gz, 505);
			double r0 = (double)(dice & 0xffff) / 65536.0;
			double r1 = (double)((dice >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((dice >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((dice >> 48) & 0xffff) / 65536.0;
			double rank = hash01(seed, gx, gz, 511);
			// Nothing here can be a tree beyond this chance, so most places are done with at once.
			if (r2 >= 0.62 && (lod > 1 || r3 < 0.9)) {
				continue;
			}
			if (rank >= keep) {
				continue;
			}
			double x = ((double)gx + 0.15 + 0.7 * r0) * SPACING, z = ((double)gz + 0.15 + 0.7 * r1) * SPACING;
			if (x < ox || z < oz || x >= ox + size || z >= oz + size) {
				continue;
			}
			Fields f;
			fields(x, z, f);
			if (f.coast < 0.5) {
				continue;
			}
			Land::Water water;
			double base = height_from_fields(x, z, f, &water);
			if (base < 1.5 || water.gap < 1.5 || base < water.lake + 0.4) {
				continue;
			}
			double nx = base - base_height(x + 2.0, z), nz = base - base_height(x, z + 2.0);
			double ny = 2.0 / std::sqrt(nx * nx + nz * nz + 4.0);
			double farm, hedge, tint, h;
			double dens = tree_density(seed, x, z, base, ny, f, farm, hedge, tint);
			if (r2 < dens * (0.4 + 0.2 * dens)) {
				if (!plant_room(x, z, base, 5.5, true, false, h)) {
					continue;
				}
				double w[TREES];
				wood_mix(seed, x, z, base, f, water.gap, farm, w);
				double pick = hash01(seed, gx, gz, 510);
				int kind = 0;
				while (kind < TREES - 1 && pick >= w[kind]) {
					pick -= w[kind++];
				}
				// Stands have an age; trees in the open grow broad, those at a wood's edge are younger.
				double age = 0.86 + 0.5 * perlin(seed + 89, x / 330.0, z / 330.0);
				double scale = (0.72 + 0.55 * r3) * std::clamp(age, 0.6, 1.2) * (0.82 + 0.2 * smoothstep(0.05, 0.5, dens));
				// In between grow the young ones.
				if (farm < 0.5 && hash01(seed, gx, gz, 513) < 0.24) {
					scale *= 0.42 + 0.3 * r1;
				}
				double turn = hash01(seed, gx, gz, 512) * 6.2831853;
				out.push_back({ kind, (float)(x - ox), (float)h, (float)(z - oz), (float)(scale * fuller), (float)turn, dice ^ (dice >> 29) });
			} else if (lod <= 1 && r3 > 0.992 - 0.05 * f.mount - (1.0 - ny) * 0.3 * (0.4 + f.mount) - (water.gap < 9.0 ? 0.04 : 0.0) && farm < 0.3) {
				// Stones: scree below cliffs, boulders by the water.
				if (!plant_room(x, z, base, 3.0, false, true, h)) {
					continue;
				}
				double scale = 0.5 + 1.9 * r1 * r1;
				out.push_back({ KINDS + (int)((dice >> 7) & 3), (float)(x - ox), (float)h, (float)(z - oz), (float)scale, (float)(r0 * 6.2831853), dice });
			}
		}
	}
	if (lod > 0) {
		return;
	}
	// Close by: undergrowth, hedges, heath and reeds on a finer grid.
	const double FINE = 2.4;
	DrawnGround drawn(*this, ox, oz, size);
	gx1 = ifloor((ox + size) / FINE), gz1 = ifloor((oz + size) / FINE);
	for (int64_t gz = ifloor(oz / FINE); gz <= gz1; gz++) {
		for (int64_t gx = ifloor(ox / FINE); gx <= gx1; gx++) {
			uint64_t dice = hash_combine(seed, gx, gz, 520);
			double r0 = (double)(dice & 0xffff) / 65536.0;
			double r1 = (double)((dice >> 16) & 0xffff) / 65536.0;
			double r2 = (double)((dice >> 32) & 0xffff) / 65536.0;
			double r3 = (double)((dice >> 48) & 0xffff) / 65536.0;
			if (r2 >= 0.72) {
				continue;
			}
			double x = ((double)gx + 0.1 + 0.8 * r0) * FINE, z = ((double)gz + 0.1 + 0.8 * r1) * FINE;
			if (x < ox || z < oz || x >= ox + size || z >= oz + size) {
				continue;
			}
			Fields f;
			fields(x, z, f);
			if (f.coast < 0.5) {
				continue;
			}
			Land::Water water;
			double base = height_from_fields(x, z, f, &water);
			const bool by_lake = std::fabs(base - water.lake) < 0.45;
			const bool wet = by_lake || (water.gap > -2.2 && water.gap < 1.2);
			if (base < 1.6 || (!wet && (water.gap < 1.2 || base < water.lake))) {
				continue;
			}
			int kind = -1;
			double scale = 1.0, room = 1.3;
			if (wet) {
				double bed = perlin(seed + 95, x / 34.0, z / 34.0);
				if (r2 < 0.6 * smoothstep(-0.05, 0.25, bed) && water.fall < 0.012 && f.mount < 0.5) {
					kind = REED;
					room = 2.7; // not up through the wall of a bridge
					scale = 0.75 + 0.5 * r3;
				}
			} else {
				double nx = base - base_height(x + 2.0, z), nz = base - base_height(x, z + 2.0);
				double ny = 2.0 / std::sqrt(nx * nx + nz * nz + 4.0);
				double farm, hedge, tint;
				double dens = tree_density(seed, x, z, base, ny, f, farm, hedge, tint);
				double green = (1.0 - f.desert) * smoothstep(0.6, 0.8, ny);
				double wood = dens * (1.0 - farm);
				double snowline = 900.0 - f.temp * 500.0;
				double high = smoothstep(150.0, 420.0, base) * (1.0 - smoothstep(snowline - 120.0, snowline + 40.0, base));
				double sandy = 1.0 - smoothstep(-0.12, 0.12, f.moist);
				double spot = perlin(seed + 96, x / 46.0, z / 46.0) + 0.5 * perlin(seed + 97, x / 15.0, z / 15.0);
				double heath = green * (1.0 - farm) * clamp01(high + sandy * 0.7 * (1.0 - smoothstep(0.1, 0.25, f.temp))) * smoothstep(0.02, 0.3, spot) * smoothstep(0.4, 0.1, f.desert);
				double p = 0.0;
				auto chance = [&](int k, double share, double s) {
					if (kind < 0 && r2 < (p += share)) {
						kind = k;
						scale = s;
					}
				};
				if (hedge > 0.35) {
					// Gaps where a gate once was.
					double gap = perlin(seed + 98, x / 17.0, z / 17.0) > 0.42 ? 0.1 : 1.0;
					chance(BUSH, 0.62 * gap, 0.75 + 0.45 * r3);
					chance(WILLOW, 0.06 * gap, 0.6 + 0.4 * r3);
				} else if (farm < 0.4) {
					double edge = wood > 0.06 && wood < 0.4 ? 1.0 : 0.0;
					chance(HEATHER, heath * 0.55 * (1.0 - 0.7 * wood), 0.7 + 0.7 * r3);
					chance(GORSE, heath * 0.025 + sandy * green * edge * 0.03, 0.6 + 0.6 * r3);
					chance(FERN, green * wood * 0.42 * smoothstep(-0.05, 0.25, f.moist) * smoothstep(-0.1, 0.3, -spot), 0.7 + 0.7 * r3);
					chance(BUSH, green * (0.006 + 0.05 * wood + 0.075 * edge) + f.desert * 0.012, 0.55 + 0.75 * r3);
					chance(WILLOW, green * ((water.gap < 9.0 ? 0.1 : 0.0) + 0.022 * wood * smoothstep(0.0, 0.2, f.temp + 0.15) + 0.03 * edge), 0.7 + 0.5 * r3);
					chance(LOG, green * wood * 0.0045, 0.7 + 0.5 * r3);
					chance(STUMP, green * wood * 0.004, 0.7 + 0.6 * r3);
				}
				room = kind == FERN || kind == HEATHER ? 1.4 : 3.0;
			}
			double h;
			if (kind < 0 || !plant_room(x, z, base, room, false, false, h)) {
				continue;
			}
			double upright;
			h = drawn.at(x, z, upright);
			if (upright < 0.6) {
				continue; // the bare bank of a cutting
			}
			out.push_back({ kind, (float)(x - ox), (float)h, (float)(z - oz), (float)scale, (float)(hash01(seed, gx, gz, 521) * 6.2831853), dice ^ (dice >> 29) });
		}
	}
	// Vineyards and orchards stand in rows along their field.
	double most = 0.0;
	for (int k = 0; k < 5; k++) {
		double x = ox + size * (k == 4 ? 0.5 : (double)(k & 1)), z = oz + size * (k == 4 ? 0.5 : (double)(k >> 1));
		Fields f;
		fields(x, z, f);
		double farm, hedge, tint;
		tree_density(seed, x, z, 50.0, 1.0, f, farm, hedge, tint);
		most = std::max(most, farm);
	}
	if (most < 0.3) {
		return;
	}
	rows_in(ox, oz, 6.0, 6.0, CROP_ORCHARD, out);
	rows_in(ox, oz, 2.2, 3.0, CROP_VINES, out);
}

void WorldGen::rows_in(double ox, double oz, double along, double across, int crop, std::vector<Plant> &out) const {
	const double size = CHUNK_BASE;
	// The piece of land in the field's own directions, with room for the wandering of the edges.
	double u0 = 1e18, u1 = -1e18, v0 = 1e18, v1 = -1e18;
	for (int k = 0; k < 4; k++) {
		double x = ox + (k & 1) * size, z = oz + (k >> 1) * size;
		double u = x * 0.906 - z * 0.423, v = x * 0.423 + z * 0.906;
		u0 = std::min(u0, u - 36.0);
		u1 = std::max(u1, u + 36.0);
		v0 = std::min(v0, v - 36.0);
		v1 = std::max(v1, v + 36.0);
	}
	for (int64_t gv = ifloor(v0 / across); gv <= ifloor(v1 / across); gv++) {
		for (int64_t gu = ifloor(u0 / along); gu <= ifloor(u1 / along); gu++) {
			double u = (double)gu * along, v = (double)gv * across;
			double x = u * 0.906 + v * 0.423, z = -u * 0.423 + v * 0.906;
			if (x < ox || z < oz || x >= ox + size || z >= oz + size) {
				continue;
			}
			double tint = plot_at(seed, x, z).tint;
			if (crop_of(tint) != crop) {
				continue;
			}
			Fields f;
			fields(x, z, f);
			Land::Water water;
			double base = height_from_fields(x, z, f, &water), h, farm, hedge;
			tree_density(seed, x, z, base, 1.0, f, farm, hedge, tint);
			if (farm < 0.6 || plot_at(seed, x, z).edge < 7.0 || water.gap < 8.0 || base < water.lake + 1.0 || base < 3.0) {
				continue;
			}
			uint64_t dice = hash_combine(seed, gu, gv, 530 + (uint64_t)crop);
			if ((dice & 31) == 0 || !plant_room(x, z, base, 6.0, crop == CROP_ORCHARD, false, h)) {
				continue;
			}
			double r = (double)((dice >> 16) & 0xffff) / 65536.0;
			bool south = f.temp > 0.1;
			int kind = crop == CROP_VINES ? VINE : (south ? OLIVE : BROADLEAF);
			double scale = (crop == CROP_VINES ? 1.0 : (south ? 0.72 : 0.34)) * (0.85 + 0.3 * r);
			// Vines stand along their row; trees turn as they like.
			double turn = crop == CROP_VINES ? 0.4365 : r * 40.0;
			out.push_back({ kind, (float)(x - ox), (float)h, (float)(z - oz), (float)scale, (float)turn, dice ^ (dice >> 29) });
		}
	}
}

// Everything that stands on one piece of land, sorted into lists ready to draw:
//   near: [[kind, shape, cell x, cell z, rows], ...] real models, for squares of 64 m
//   far:  rows for the pictures of all the trees
//   rocks: [[which, rows], ...]
//   solid: kind (or -1 for a stone), x, y, z, scale of what stops a car
// A row is a 3x4 transform and four values: two dice, the picture's place, the tree's rank.
Dictionary WorldGen::build_plants(int64_t lod, int64_t ix, int64_t iz) {
	Dictionary out;
	if (lod > 3) {
		return out;
	}
	std::vector<Plant> plants;
	plants_in((int)lod, ix, iz, plants);
	const double size = CHUNK_BASE * (double)(1LL << lod);
	const double CELL = 64.0;
	std::map<int, std::vector<float>> near;
	std::vector<float> far, rocks[4], solid;
	for (const Plant &p : plants) {
		double r1 = (double)(p.dice & 0x3ff) / 1024.0, r2 = (double)((p.dice >> 10) & 0x3ff) / 1024.0;
		if (p.kind >= KINDS) {
			// Stones lie at a slight tilt.
			double c = std::cos(p.turn), s = std::sin(p.turn), k = p.scale * 1.3, ky = k * (0.7 + 0.4 * r1);
			double tx = (r1 - 0.5) * 0.4, tz = (r2 - 0.5) * 0.4;
			const float row[12] = {
				(float)(c * k), (float)(tx * ky), (float)(s * k), (float)(p.x - size * 0.5),
				(float)(-(tx * c - tz * s) * k), (float)ky, (float)(-(tx * s + tz * c) * k), (float)(p.y - 0.14 * p.scale),
				(float)(-s * k), (float)(tz * ky), (float)(c * k), (float)(p.z - size * 0.5)
			};
			rocks[p.kind - KINDS].insert(rocks[p.kind - KINDS].end(), row, row + 12);
			if (lod == 0 && p.scale > 1.1) {
				const float v[5] = { -1.0f, p.x, p.y, p.z, p.scale };
				solid.insert(solid.end(), v, v + 5);
			}
			continue;
		}
		const bool tree = p.kind < TREES;
		int cx = std::min((int)(p.x / CELL), (int)(size / CELL) - 1), cz = std::min((int)(p.z / CELL), (int)(size / CELL) - 1);
		int64_t wx = ix * (1LL << lod) * 2 + cx, wz = iz * (1LL << lod) * 2 + cz;
		// Two of the four shapes in any one square: fewer things to draw, and nobody can tell.
		uint64_t which = hash_combine(seed, wx, wz, 540 + (uint64_t)p.kind);
		int variant = (int)((which & 3) + ((p.dice >> 21) & 1) * (1 + ((which >> 2) & 1))) & 3;
		if (!tree) {
			variant = (int)(which & 3);
		}
		double wide = p.scale * (0.88 + 0.24 * r2);
		double c = std::cos(p.turn) * wide, s = std::sin(p.turn) * wide;
		float row[16] = {
			(float)c, 0.0f, (float)s, p.x,
			0.0f, p.scale, 0.0f, p.y - (tree ? 0.15f : 0.04f),
			(float)-s, 0.0f, (float)c, p.z,
			(float)r1, (float)r2, (float)((p.kind * 4 + variant + 0.5) / 64.0), 0.0f
		};
		if (tree) {
			row[3] -= (float)(size * 0.5);
			row[11] -= (float)(size * 0.5);
			far.insert(far.end(), row, row + 16);
			row[3] += (float)(size * 0.5);
			row[11] += (float)(size * 0.5);
		}
		if (lod == 0) {
			row[3] -= (float)((cx + 0.5) * CELL);
			row[11] -= (float)((cz + 0.5) * CELL);
			std::vector<float> &v = near[p.kind * 64 + variant * 16 + cx * 4 + cz];
			v.insert(v.end(), row, row + 16);
			if (tree) {
				const float v2[5] = { (float)p.kind, p.x, p.y, p.z, p.scale };
				solid.insert(solid.end(), v2, v2 + 5);
			}
		}
	}
	auto packed = [](const std::vector<float> &v) {
		PackedFloat32Array a;
		a.resize((int64_t)v.size());
		if (!v.empty()) {
			memcpy(a.ptrw(), v.data(), v.size() * sizeof(float));
		}
		return a;
	};
	Array near_out, rocks_out;
	for (const auto &e : near) {
		Array one;
		one.append(e.first / 64);
		one.append((e.first / 16) % 4);
		one.append((e.first / 4) % 4);
		one.append(e.first % 4);
		one.append(packed(e.second));
		near_out.append(one);
	}
	for (int k = 0; k < 4; k++) {
		if (!rocks[k].empty()) {
			Array one;
			one.append(k);
			one.append(packed(rocks[k]));
			rocks_out.append(one);
		}
	}
	out["near"] = near_out;
	out["far"] = packed(far);
	out["rocks"] = rocks_out;
	out["solid"] = packed(solid);
	return out;
}

// The same plants as plain lists of x, y, z, scale, turn, for those who only ask what is in the way:
// 0 pointed trees, 1 round ones, 2 pines, 3 small ones of dry country, 4 bushes, 5 stones.
Dictionary WorldGen::build_scatter(int64_t lod, int64_t ix, int64_t iz) {
	Dictionary out;
	if (lod > 3) {
		return out;
	}
	static const int GROUP[KINDS] = { 0, 1, 2, 3, 1, 3, 0, 3, 1, 1, 4, 4, -1, -1, -1, 4, -1, -1, -1 };
	std::vector<Plant> plants;
	plants_in((int)lod, ix, iz, plants);
	PackedFloat32Array lists[6];
	for (const Plant &p : plants) {
		int g = p.kind >= KINDS ? 5 : GROUP[p.kind];
		if (g < 0) {
			continue;
		}
		const float v[5] = { p.x, p.y, p.z, p.scale, p.turn };
		for (float n : v) {
			lists[g].append(n);
		}
	}
	for (int g = 0; g < 6; g++) {
		out[g] = lists[g];
	}
	return out;
}

} // namespace godot
