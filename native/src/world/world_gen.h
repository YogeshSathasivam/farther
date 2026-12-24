// Endless world generator: terrain height, biomes, the road network, and the
// mesh data for terrain chunks, roads and vegetation. Everything is a pure
// function of the seed, so the same seed gives the same world everywhere.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

#include <cstdint>
#include <memory>
#include <shared_mutex>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace godot {

class WorldGen : public RefCounted {
	GDCLASS(WorldGen, RefCounted)

public:
	static constexpr double CELL = 3000.0; // road network cell size, metres
	static constexpr double ROAD_MARGIN = 700.0; // how far a road may stray outside its cells
	static constexpr double ROAD_STEP = 6.0; // spacing of road samples
	static constexpr double BUCKET = 64.0; // spatial index bucket size
	static constexpr double CHUNK_BASE = 128.0; // size of a level-0 terrain chunk
	static constexpr int CHUNK_N = 64; // quads per chunk side

	enum Surface {
		SURF_ASPHALT = 0,
		SURF_GRAVEL = 1,
		SURF_GRASS = 2,
		SURF_DIRT = 3,
		SURF_SAND = 4,
		SURF_SNOW = 5,
		SURF_ROCK = 6,
		SURF_WATER = 7,
	};

	struct Fields {
		double cont, coast, inland, mount, hfield, moist, temp, desert;
	};

	struct NodeInfo {
		bool exists = false;
		double x = 0, z = 0;
		float y = 0;
		int type = 0; // 0 junction, 1 village, 2 town, 3 city, 4 landmark
		float radius = 12.0f; // paved junction radius
	};

	// Something built on levelled ground beside a road. u runs along it, v
	// away from the road; the road side is v = -half_v.
	struct Site {
		int kind = 0; // 0 none, 1 airfield, 2 quarry, 3 race circuit
		double x = 0.0, z = 0.0, y = 0.0; // middle and height
		double ux = 1.0, uz = 0.0, vx = 0.0, vz = 1.0;
		double half_u = 0.0, half_v = 0.0;
		double gate_u = 0.0; // where its drive comes in
		double road_v = 0.0; // v of the edge of the road
		double road_y = 0.0;
		bool flip = false; // mirrored end for end
		uint64_t salt = 0;
	};

	struct Road {
		int64_t ci = 0, cj = 0;
		int dir = 0;
		int cls = 1; // 0 main, 1 secondary, 2 gravel track
		double half_width = 3.5;
		float speed_limit = 80.0f;
		std::vector<double> x, z;
		std::vector<float> y, bank, drop_l, drop_r;
		std::vector<uint8_t> bridge;
		std::vector<uint8_t> built; // 0 open country, 1 village, 2 town, 3 city, 4 farm
		std::vector<float> extra; // extra width of level ground each side, for buildings
		std::vector<uint8_t> tunnel; // 1 from portal to portal, both included
		std::vector<float> inside; // metres to the nearest portal, 0 outside
		double length = 0.0;
		Site site; // kind 0 when it turned out to be in the way of something
		Site planned;
		NodeInfo a, b;
	};

	struct SegRef {
		const Road *road;
		int idx;
	};

	struct RoadHit {
		double weight = 0.0; // 1 on the road, falling to 0 at the edge of its earthworks
		double target = 0.0; // height the terrain is pulled towards
		double dist = 1e18; // lateral distance from the centre line
		double verge = 0.0; // 1 on the road surface, falling to 0 a few metres beyond its edge
		double lateral = 0.0; // signed, positive to the right of travel
		double along = 0.0;
		const Road *road = nullptr;
		double extra = 0.0; // level building ground beside the nearest road, metres
		int built = 0; // what kind of place the nearest road runs through here
		bool on_bridge = false;
		bool junction = false;
		double inside = -1.0; // in or above a tunnel: metres to its nearest portal
		double tunnel_y = 0.0; // the ground a wheel would find in there
		const Site *site = nullptr; // a site this ground belongs to or borders on
		double site_out = 1e9; // metres outside its level ground, negative within
		double paved_out = 1e9; // metres from its paving, negative on it
		uint8_t portal = 0; // near a tunnel mouth: 1 on the road before it, 2 over its roof
	};
	static constexpr double TUNNEL_SIDE = 1.9; // from the edge of the road to the wall
	static constexpr double TUNNEL_ROOF = 7.6; // least height of the ground over the road

	WorldGen();
	~WorldGen();

	void set_seed(int64_t p_seed);
	int64_t get_seed() const { return (int64_t)seed; }
	void set_hilliness(double v);
	double get_hilliness() const { return hilliness; }
	void set_road_twist(double v);
	double get_road_twist() const { return road_twist; }

	double base_height(double x, double z) const;
	double height(double x, double z);
	PackedFloat32Array biome_at(double x, double z) const;
	PackedFloat32Array surface_at(double x, double z);

	Dictionary get_node(int64_t ci, int64_t cj, int64_t k = 0) const;
	Dictionary get_cell(int64_t ci, int64_t cj);
	bool has_road(int64_t ci, int64_t cj, int64_t dir) const;
	Dictionary get_road(int64_t ci, int64_t cj, int64_t dir);
	Dictionary get_site(int64_t ci, int64_t cj, int64_t dir);
	static PackedVector3Array circuit_line();
	Dictionary build_road_section(int64_t ci, int64_t cj, int64_t dir, int64_t i0, int64_t i1, int64_t stride);
	Dictionary build_chunk(int64_t lod, int64_t ix, int64_t iz, bool with_collision);
	Dictionary build_scatter(int64_t lod, int64_t ix, int64_t iz);
	PackedFloat32Array build_grass(int64_t gx, int64_t gz, double cell_size, double spacing);
	Dictionary find_spawn(double near_x, double near_z, int64_t want_biome);
	Dictionary nearest_road(double x, double z, double max_dist);
	PackedByteArray build_map(double centre_x, double centre_z, double metres_per_pixel, int64_t size, bool with_roads);
	void ensure_region(double minx, double minz, double maxx, double maxz);
	int64_t get_cached_cell_count() const;
	void clear_cache();
	int64_t evict_far(double x, double z, double radius);

protected:
	static void _bind_methods();

private:
	uint64_t seed = 1;
	double hilliness = 1.0;
	double road_twist = 1.0;

	mutable std::shared_mutex mtx;
	std::unordered_map<uint64_t, std::vector<std::unique_ptr<Road>>> cells; // owned roads per cell
	std::unordered_map<uint64_t, std::vector<SegRef>> buckets;
	std::unordered_map<uint64_t, std::vector<NodeInfo>> node_buckets;
	std::unordered_map<uint64_t, std::vector<const Site *>> site_buckets; // only sites known to have the ground to themselves
	std::unordered_set<uint64_t> settled; // cells whose sites have been checked against every road that could reach them

	static uint64_t key(int64_t a, int64_t b) { return ((uint64_t)(uint32_t)a << 32) | (uint64_t)(uint32_t)b; }

	void fields(double x, double z, Fields &f) const;
	double height_from_fields(double x, double z, const Fields &f) const;
	NodeInfo node_at(int64_t ci, int64_t cj) const;
	Array arms_at(int64_t ci, int64_t cj) const;
	bool edge_exists(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const;
	void ensure_roads(double minx, double minz, double maxx, double maxz, double reach);
	void settle_cell(int64_t ci, int64_t cj);
	void index_site(const Site &st);
	bool site_is_free(const Road &road) const;
	std::unique_ptr<Road> generate_road(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const;
	void place_site(Road &road) const;
	void site_query(double x, double z, double base, double widen, bool road_owns, RoadHit &hit) const;
	void ensure_cell_locked_free(int64_t ci, int64_t cj);
	void index_cell(const std::vector<std::unique_ptr<Road>> &made, const NodeInfo &self);
	const Road *find_road(int64_t ci, int64_t cj, int dir) const;
	// A point on the smooth curve through a road's samples; f counts samples from the start.
	struct CurvePoint {
		double x, z, y, bank;
		double tx, tz, grade; // direction of travel, level, and metres climbed per metre
	};
	static CurvePoint road_curve(const Road &r, double f);
	void road_query(double x, double z, double base, double widen, RoadHit &hit) const;
	double height_nolock(double x, double z, double widen, RoadHit *out_hit = nullptr) const;
	void splat(double x, double z, double h, double ny, const Fields &f, float &rock, float &sand, float &snow, float &dirt) const;
};

} // namespace godot
