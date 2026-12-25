// The shape of the land and the course of its water, with nothing in it about
// roads or drawing. Everything is a pure function of the seed and the position.
//
// The land is built the way water builds it. A loose net of points covers the
// world; each point drains to its lowest neighbour, hollows spill over their
// lowest edge, and so every point has a way down to a lake or the sea. The bed
// of each stream falls all the way. The ground then rises from the streams on
// both sides, gently in farmland, steeply in the mountains, up to where it meets
// the ground rising from the next stream: that is where the ridges are.
//
// Two things are worked out in blocks and kept: the drainage net, and squares of
// finished ground ("tiles") which height() only has to look up and roughen.
#pragma once
#include "../util/quick_lock.h"

#include <array>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace godot {

class Land {
public:
	static constexpr double SEA = -0.15; // level of the sea
	static constexpr double TILE = 2048.0; // side of a tile
	static constexpr int CELLS = 64; // ground samples along a tile, 32 m apart
	static constexpr int FCELLS = 16; // samples of the slow fields, 128 m apart

	// What kind of country a place is in. All but the first five run from 0 to 1.
	struct Fields {
		double cont, coast, inland, mount, hfield, moist, temp, desert;
		double dune = 0.0; // sand sea, within the desert
		double mesa = 0.0; // tableland cut by canyons, within the desert
		double cliff = 0.0; // the coast stands up as cliffs
	};

	// The nearest running or standing water.
	struct Water {
		double gap = 1e9; // metres to the edge of a river, negative on it
		double level = 0.0; // of that river, beside this point
		double half = 0.0; // half its width
		double tx = 1.0, tz = 0.0; // the way it flows
		double fall = 0.0; // metres it drops per metre
		double lake = -1e9; // level of a lake that fills the hollow here, if any
		double bank = -1e9, cut = 1e9; // lowest and highest the land beside the rivers here may be
		double shore = 1.0; // 0 at the edge of a lake, 1 well away from it
		double under = 0.0; // 1 below a lake
	};

	// Lets one thread work a thing out while the others that want the same thing wait for it.
	class Once {
		std::mutex m;
		std::condition_variable cv;
		std::unordered_set<uint64_t> keys;

	public:
		bool claim(uint64_t k); // false: somebody else was at it, and has just finished
		void done(uint64_t k);
	};

	// One stretch of river as a line of points.
	struct Reach {
		struct Point {
			double x, z;
			float level, half, fall;
		};
		uint64_t id = 0;
		std::vector<Point> line;
		bool into_lake = false;
	};

	explicit Land(uint64_t p_seed, double p_hilliness);

	void fields(double x, double z, Fields &f) const;
	double height(double x, double z) const;
	double height(double x, double z, const Fields &f, Water *out = nullptr) const;
	// For samples taken "step" metres apart: close enough, and quick over whole regions.
	double height_coarse(double x, double z, double step, Fields &f) const;
	void water(double x, double z, Water &w) const;
	// Level of the water standing over a point whose ground is at h, or NAN when it is dry.
	double water_level(double x, double z, double h) const;
	// A quick look at country nobody may ever go to: the height without its small shapes, how far
	// it is to a river (at most 900 m, good to 50 m or so) and the level of a lake here, or -1e9.
	double survey(double x, double z, Fields &f, double &gap, double &lake) const;
	// How high the country lies at one point, before rivers and lakes: works out nothing else, so it is
	// the thing to ask for a few points in far country, where survey() would make a whole tile for each.
	double outlook(double x, double z, Fields &f) const;
	// Every stretch of river touching a box.
	void reaches(double minx, double minz, double maxx, double maxz, std::vector<std::shared_ptr<const Reach>> &out) const;
	// The middle of the nearest stretch of a kind of country (numbers as in WorldGen::find_spawn).
	bool nearest_country(double x, double z, int want, double &ox, double &oz) const;
	// Level of the lake whose water may cover part of a square 32 m across (128 m at level 1), or -1e9.
	double lake_square(int level, int64_t ix, int64_t iz) const;

	// Works out the ground of a box that is about to be needed, on several threads at once.
	void prepare(double minx, double minz, double maxx, double maxz) const;

	// Does a few pieces of work on several threads at once, and comes back when all are done.
	static void share(size_t count, const std::function<void(size_t)> &work);

	size_t tile_count() const;
	void evict_far(double x, double z, double radius) const;

private:
	static constexpr double NET = 640.0; // spacing of the drainage net
	static constexpr double ROW = NET * 0.8660254;
	static constexpr int BLOCK = 48; // net points along a drainage block
	static constexpr int NF = 11; // fields kept per tile

	struct NetPoint {
		float x = 0, z = 0; // from the block's own corner
		float e = 0; // the lie of the land
		float bed = 0; // lowest ground here
		float level = 0; // water, if any flows
		float half = 0; // half width of the river, 0 when it is a dry fold in the ground
		float gather = 0; // how much land drains through here
		float len = 0; // how far down its stream it is, in points
		float lake = -1e9f; // level of the lake it lies in
		int8_t to = -1; // which neighbour it drains to; -1 sea or end
		uint8_t ins = 0; // which neighbours drain into it
	};
	struct RawPoint { // a point of the net before water has run over it
		double x, z;
		float e, cut, wet, dry, deep;
	};
	static constexpr int PATCH = 16; // points along a patch of them, shared by all blocks that look at it
	typedef std::array<RawPoint, PATCH * PATCH> Patch;
	struct Block {
		int64_t bi = 0, bj = 0;
		std::vector<NetPoint> pts;
	};
	struct Seg { // a straight piece of river, in the world
		float x, z, dx, dz, len;
		float l0, l1, h0, h1;
	};
	struct Tile {
		double step = 32.0;
		std::vector<float> ground; // (CELLS + 3)^2, from one sample before the corner
		std::vector<float> field; // (FCELLS + 3)^2 * NF
		std::vector<float> gaps; // at level 1: how far to a river, at most 900 m
		std::vector<float> lakes; // (CELLS + 3)^2, or empty
		std::vector<float> shore; // two for each: how far from a lake's edge, and whether below it
		std::vector<Seg> segs;
		std::array<uint32_t, 32 * 32 + 1> first{}; // segments near each 64 m square
		std::vector<uint32_t> list;
		std::vector<std::shared_ptr<const Reach>> reaches;
	};
	struct Curve { // one bend of a stream: from the middle of one link to the middle of the next
		double x0, z0, x1, z1, x2, z2;
		float b0, b1, b2; // bed
		float l0, l1, l2; // level
		float h0, h1, h2; // half width
		float len;
		float lake; // of the lake it lies in
		uint64_t id;
	};

	uint64_t seed;
	double hilliness;
	uint64_t token; // tells copies of the cache apart

	mutable QuickLock mtx;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Tile>> tiles[3]; // samples 32, 128 and 512 m apart
	mutable QuickLock net_mtx;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Block>> blocks;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Patch>> patches;
	mutable Once tiles_made[3], blocks_made;

	void raw_fields(double x, double z, Fields &f, double *lift = nullptr) const;
	struct Lattice { // slow fields already worked out round a tile
		int64_t i0 = 0, j0 = 0, w = 0;
		std::vector<uint8_t> known;
		std::vector<double> v;
	};
	void edge_fields(double x, double z, double fstep, Fields &f, Lattice *kept = nullptr) const;
	double lie(double x, double z, const Fields &f, double lift) const;
	void bend(double x, double z, double mount, double &ox, double &oz) const;
	std::shared_ptr<const Block> block(int64_t bi, int64_t bj) const;
	std::shared_ptr<const Block> make_block(int64_t bi, int64_t bj) const;
	std::shared_ptr<const Patch> make_patch(int64_t pi, int64_t pj) const;
	void patches_for(int64_t i0, int64_t j0, int64_t i1, int64_t j1, std::vector<std::shared_ptr<const Patch>> &out) const;
	void curves_near(double minx, double minz, double maxx, double maxz, std::vector<Curve> &out) const;
	std::shared_ptr<const Tile> make_tile(int level, int64_t ix, int64_t iz) const;
	const Tile &tile(int level, int64_t ix, int64_t iz) const;
	static double sample(const std::vector<float> &grid, double gx, double gz);
	static double sample_flat(const std::vector<float> &grid, double gx, double gz);
	static void sample_fields(const Tile &t, double lx, double lz, Fields &f);
	void near_water(const Tile &t, double lx, double lz, double slope, Water &w) const;
	double roughen(double x, double z, double g, const Fields &f, const Water &w) const;
	static void neighbour(int64_t i, int64_t j, int k, int64_t &oi, int64_t &oj);
};

} // namespace godot
