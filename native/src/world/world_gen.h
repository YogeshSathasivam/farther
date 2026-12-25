// Endless world generator: terrain height, biomes, the road network, and the
// mesh data for terrain chunks, roads and vegetation. Everything is a pure
// function of the seed, so the same seed gives the same world everywhere.
#pragma once

#include "../util/quick_lock.h"
#include "land.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include "rail_path.h"
#include "world_rails.h"
#include "world_town.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <functional>
#include <memory>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace godot {

struct TurnFields;

struct Plant;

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

	using Fields = Land::Fields;

	struct NodeInfo {
		bool exists = false;
		double x = 0, z = 0;
		float y = 0;
		int type = 0; // 0 junction, 1 village, 2 town, 3 city, 4 landmark
		float radius = 12.0f; // how far out along its roads the junction reaches
		int64_t ci = 0, cj = 0;
		int k = 0;
		double gx = 0.0, gz = 0.0; // slope of its surface
		double core = 12.0; // the disc round its middle that is all paved
		double ring = 0.0; // roundabouts: radius of the middle of the lane round it
		int control = 0; // see town::Control
		int district = 0;
		bool dead_end = false;
		double turn = 0.0; // how far its roads are turned from the points of the compass
		double pop = 0.0; // how thickly settled the country is, 0 to 1
		bool outside = false; // of the motorway net
		struct Arm {
			int64_t ci, cj;
			int n;
			bool starts;
		};
		std::vector<Arm> arms;
		double level(double px, double pz) const { return y + gx * (px - x) + gz * (pz - z); }
	};

	// Something built on levelled ground beside a road. u runs along it, v
	// away from the road; the road side is v = -half_v.
	struct Site {
		int kind = 0; // 0 none, 1 airfield, 2 quarry, 3 race circuit, 10 and up a small place (world_sites.cpp)
		double x = 0.0, z = 0.0, y = 0.0; // middle and height
		double ux = 1.0, uz = 0.0, vx = 0.0, vz = 1.0;
		double half_u = 0.0, half_v = 0.0;
		double gate_u = 0.0; // where its drive comes in
		double road_v = 0.0; // v of the edge of the road
		double road_y = 0.0; // the road's own edge there
		double road_slope = 0.0; // and how it climbs, per metre of u
		bool flip = false; // mirrored end for end
		uint64_t salt = 0;
	};

	// Where a road between two cells crosses a motorway.
	struct Crossing {
		int64_t si, sj;
		int dir; // which motorway
		double along, along_m; // metres along the road and along the motorway
		double sine; // of the angle between them
		bool over; // the road passes over it, not under
	};

	struct Road {
		int64_t ci = 0, cj = 0;
		int dir = 0; // the last part of its key: see ROADS_OPEN
		int kind = 0; // 0 road, 1 street, 2 motorway, 3 slip road, 4 private, 5 railway (y is the ground the tracks lie on)
		int lanes = 1; // each way, or in all when it is one way
		double lane_width = 3.3, median = 0.0, park = 0.0, pave = 0.0;
		bool one_way = false;
		int district = 0;
		int name = 0; // number of its name within the settlement, 0 for none
		int64_t to_ci = 0, to_cj = 0; // roads from outside: the cell they come from; motorways: that of a place ahead
		int64_t from_ci = 0, from_cj = 0; // motorways: that of a place the other way
		double shoulder = 0.0; // motorways: the hard shoulder beyond the lanes
		std::vector<float> left, right; // motorways and slip roads: how far it is paved each side of the middle
		std::vector<float> verge_l; // slip roads: how wide a verge has room between it and the motorway
		std::vector<uint8_t> beside; // slip roads: 1 while it lies against the motorway, on its left
		std::vector<Crossing> crossings;
		int rank = 0; // streets: see town::Street
		bool in_town = false;
		int cls = 1; // 0 main, 1 secondary, 2 gravel track
		double half_width = 3.5;
		float speed_limit = 80.0f;
		double town_a = 0.0, town_b = 0.0; // open roads: how far from each end the houses of a place still line it, and its limit holds
		std::vector<double> x, z;
		std::vector<float> y, bank, drop_l, drop_r;
		std::vector<uint8_t> bridge;
		std::vector<uint8_t> built; // 0 open country, 1 village, 2 town, 3 city, 4 farm
		std::vector<float> extra; // extra width of level ground each side, for buildings
		std::vector<uint8_t> tunnel; // 1 from portal to portal, both included
		std::vector<float> inside; // metres to the nearest portal, 0 outside
		double length = 0.0;
		double firm() const { return half_width + shoulder; } // for driving on
		double wide() const { return half_width + park + pave + shoulder; }
		double paved(size_t i) const { return right.empty() ? half_width + park : (double)std::max(left[i], right[i]); }
		int laid = 0; // see raw_road(): 0 as if there were no railways, 1 by the motorways as they are with them, 2 round a railway
		double tightest = 1e4; // radius in metres of its tightest bend, measured over 12 m each way and point by point
		Site site; // kind 0 when it turned out to be in the way of something
		Site planned;
		std::vector<Site> spots, spots_planned; // the small places along it, and as first planned
		NodeInfo a, b;
		std::vector<RailCross> crosses; // where it gets across a railway
		Site station; // the ground of the station beside such a crossing
		std::shared_ptr<const RailLine> line; // railways: the line this is a piece of, and its first point there
		size_t line_at = 0;
	};

	// Keys of roads: ci, cj and a number. 0 to 3 are the roads to the next cells to the
	// east, south, south-east and north-east, and 4 to 7, 8 to 11 and so on their further
	// parts where a hamlet or a motorway junction lies on the way. Streets of the cell's own settlement come after ROADS_OPEN,
	// those of the hamlet on road d from (d + 1) * PER_PLACE. Nodes are numbered likewise,
	// with 0 the middle of the cell's own settlement or its lonely junction.
	static constexpr int ROADS_OPEN = 32;
	static constexpr int PER_PLACE = 8192;
	static constexpr int MOTORWAYS = 6 * PER_PLACE; // roads and nodes of the motorway net begin here
	static constexpr double LANE_WIDE = 3.65, MEDIAN = 4.2; // of motorways
	static constexpr int WIDE = 4; // cells along each side of a square of the motorway net
	static constexpr double CLEAR = 7.2; // from the surface of a motorway to that of a bridge over it

	// A road between the middles of two cells, before settlements cut it up.
	typedef std::vector<std::unique_ptr<Road>> Roads;
	typedef std::vector<std::shared_ptr<const Road>> RawRoads;

	// Where a road is given room in the corners it has at the ends of its straight pieces. See ease_ends().
	struct Ease {
		double keep_a = 0.0, keep_b = 0.0; // so many metres from either end stay as they are
		double stop_a = 1e9, stop_b = 1e9; // and everything beyond so many
		// Made: whatever lay beyond `until` metres along the road lies `by` metres further along now.
		double until_a = 0.0, by_a = 0.0, until_b = 0.0, by_b = 0.0;
		int pin_a = 0, far_a = 0, pin_b = 0, far_b = 0; // points from either end: still up to pin, moved up to far
		int was_a = 0, was_b = 0; // the point `far` as it was numbered before
		double along(double s) const { return s + (s >= until_a ? by_a : 0.0) + (s >= until_b ? by_b : 0.0); }
	};
	struct Eased {
		std::shared_ptr<const Road> road;
		Ease ease;
	};

	struct Settlement {
		town::Plan plan;
		NodeInfo middle;
		double radius = 0.0;
		int style = 0;
		int slot = 0; // 0 the cell's own, d + 1 on its road d
		int first_node = 0, first_street = 0;
		struct Way { // a road that comes in from outside
			int64_t ci, cj;
			int dir;
			bool starts; // whether it runs away from the settlement
			double at; // metres along it where the middle of the settlement is
			int first_piece; // number of its first piece as a road
		};
		std::vector<Way> ways;
	};
	typedef std::array<std::shared_ptr<const Settlement>, 5> Settlements;

	struct Cell {
		Roads roads;
		std::vector<std::unique_ptr<NodeInfo>> nodes;
		std::shared_ptr<const Settlements> places;
		// The lots of each settlement as they stand once its streets are there: see settle_lots.
		std::array<std::vector<town::Lot>, 5> lots, facilities;
		std::vector<std::shared_ptr<const Settlement>> services; // beside motorways
		Roads rails; // the pieces of railway that lie in its square
	};

	// The motorway net: see world_motorway.cpp.
	struct CurvePoint {
		double x, z, y, bank;
		double tx, tz, grade; // direction of travel, level, and metres climbed per metre
	};
	struct Hub {
		bool exists = false;
		int64_t si = 0, sj = 0;
		double x = 0.0, z = 0.0, y = 0.0, turn = 0.0;
		bool arm[4] = { false, false, false, false }; // to the east, south, west and north
		double angle[4] = { 0.0, 0.0, 0.0, 0.0 };
		int count = 0, through = -1; // the way that runs through it: 0 east to west, 1 south to north, 4 and more a bend
		bool junction = false;
	};
	struct Motorway {
		int64_t si = 0, sj = 0;
		int dir = 0, number = 0, lanes = 2;
		double shoulder = 3.0, length = 0.0;
		std::vector<double> x, z, s;
		std::vector<float> y, bank, inside; // inside: metres to the nearest mouth of the tunnel it is in
		std::vector<uint8_t> bridge, tunnel;
		std::vector<RailCross> crosses; // the railways it meets, by metres along it
		double edge() const { return MEDIAN * 0.5 + lanes * LANE_WIDE + 0.35; }
		CurvePoint at(double d) const;
	};
	struct Lay { // where slip roads run beside a motorway: at a junction or at services
		double d; // metres along it to their middle
		double reach, flat; // from there to their ends, and how much of that lies straight beside it
	};
	struct Interchange { // on a road between two cells
		int64_t ci, cj;
		int dir;
		double s0, s1; // metres along it to its two roundabouts
		NodeInfo a, b;
	};
	struct MotorwayPlan {
		std::vector<std::shared_ptr<const Settlement>> services;
		Roads roads;
		std::vector<NodeInfo> nodes;
		std::vector<Interchange> junctions;
	};
	struct Part { // of a road between two cells
		double s0 = 0.0, s1 = 0.0;
		int first = 0, last = 0; // what its ends are: 0 an outer end, 1 a hamlet, 2 and 3 the roundabouts of a junction
		NodeInfo a, b; // for roundabouts only
	};

	struct SegRef {
		const Road *road;
		int idx;
		bool operator==(const SegRef &o) const { return road == o.road && idx == o.idx; }
	};

	struct RoadHit {
		double weight = 0.0; // 1 on the road, falling to 0 at the edge of its earthworks
		double target = 0.0; // height the terrain is pulled towards
		double dist = 1e18; // lateral distance from the centre line
		double beyond = 1e18; // the same from its edge, negative on it; the least of these picks the road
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
		const Settlement *place = nullptr; // the settlement this ground was shaped for
		double share = 0.0; // how much say it has, 0 to 1
		const town::Lot *lot = nullptr; // the lot this is on
		bool mown = false; // before the door of a house
		int town = 0; // ground in a settlement: 1 lawns and gardens, 2 paved or trodden, where nothing grows, 3 lawn beside a corner, kept short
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
	double drawn_height(double x, double z, std::unordered_map<uint64_t, double> &corners) const;
	PackedFloat32Array drawn_heights(const PackedVector3Array &at, double ox, double oz);
	PackedFloat32Array lay_of_lot(double x, double z, double y, double yaw, double w, double d); // see world_network.cpp
	// For each place (x, z by turns) 1 where a road, a junction with its rounded corners or a roundabout has
	// tarmac within margin metres. Not counted: the road with the key `own`, the pavements and the islands' edges.
	PackedByteArray on_tarmac(const PackedFloat64Array &places, double margin, Vector3i own);
	// Level of the sea, lake or river over a place, or NAN when it is dry.
	double water_level_at(double x, double z) const;
	// Metres to the edge of the nearest river, negative on it. Large when there is none within about 80 m.
	double river_gap(double x, double z) const;
	// Every stretch of river touching a box: "points" x, level, z, half its width; "falls" metres dropped per metre.
	Array rivers_near(double minx, double minz, double maxx, double maxz) const;

	Dictionary get_node(int64_t ci, int64_t cj, int64_t k = 0);
	Dictionary get_cell(int64_t ci, int64_t cj);
	void motorways_ahead(double x, double z, double reach) const;
	bool has_cell(int64_t ci, int64_t cj) const;
	bool ready_around(double x, double z, double reach) const;
	bool has_road(int64_t ci, int64_t cj, int64_t dir) const;
	Dictionary get_road(int64_t ci, int64_t cj, int64_t dir);
	Dictionary get_site(int64_t ci, int64_t cj, int64_t dir);
	Array get_spots(int64_t ci, int64_t cj, int64_t dir);
	static PackedVector3Array circuit_line();
	Dictionary build_road_section(int64_t ci, int64_t cj, int64_t dir, int64_t i0, int64_t i1, int64_t stride);
	static constexpr double TILE = 256.0; // size of the squares that streets are merged into
	PackedInt32Array get_street_tiles(int64_t ci, int64_t cj);
	Dictionary build_street_tile(int64_t ci, int64_t cj, int64_t tx, int64_t tz, int64_t lod, double drive_side);
	Dictionary build_chunk(int64_t lod, int64_t ix, int64_t iz, bool with_collision);
	Dictionary build_water(int64_t ix, int64_t iz, bool near) const;
	Dictionary build_scatter(int64_t lod, int64_t ix, int64_t iz);
	Dictionary build_plants(int64_t lod, int64_t ix, int64_t iz);
	String wood_at(double x, double z) const; // the kind of wood here, empty in the open
	String crop_at(double x, double z) const; // what the field there is used for, or nothing outside farmland
	PackedFloat32Array build_grass(int64_t gx, int64_t gz, double cell_size, double spacing);
	Dictionary motorway_spawn(double near_x, double near_z);
	Dictionary find_spawn(double near_x, double near_z, int64_t want_biome);
	Dictionary nearest_road(double x, double z, double max_dist);
	Dictionary road_under(Vector3 at, Vector3 facing, double origin_x, double origin_z, double max_dist);
	Dictionary map_tile(double x0, double z0, double step, int64_t n) const;
	Dictionary get_place(int64_t ci, int64_t cj) const;
	PackedFloat64Array road_line(int64_t ci, int64_t cj, int64_t dir) const;
	Dictionary plan_route(Vector3i from, double at, bool forward, Vector3i to, double to_at, int64_t to_side, Vector3i to_node, int64_t profile, double turn_cost, double drive_side, Array tight = Array()) const;
	Dictionary plan_turn(Vector3i from, bool from_forward, Vector3i to, bool to_forward, double lane_in, double lane_out, const Dictionary &body, double drive_side);
	double turn_room(Vector3i node, double x, double z) const;
	PackedFloat64Array plan_shunt(Vector3i node, Vector2 start, Vector2 facing, Vector2 gate, Vector2 out, const Dictionary &body, double room) const;
	static constexpr double RAIL_TILE = 15000.0; // side of the squares that railways are laid out in
	static constexpr int RAIL = 5; // the kind of a road that is a railway
	Dictionary get_rail(int64_t ti, int64_t tj, int64_t n) const;
	Ref<RailPath> make_rail_path(int64_t ti, int64_t tj, int64_t n) const;
	Array get_rails_near(double minx, double minz, double maxx, double maxz) const;
	void rails_near(double minx, double minz, double maxx, double maxz, std::vector<std::shared_ptr<const RailLine>> &out, bool only_course = false) const;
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
	std::unique_ptr<Land> land; // the shape of the land and its water
	std::unique_ptr<Land> old_land; // the one before, in case a worker is still reading it
	void new_land();

	mutable QuickLock mtx;
	std::unordered_map<uint64_t, Cell> cells; // what each cell owns
	std::unordered_map<uint64_t, std::vector<SegRef>> buckets;
	std::unordered_map<uint64_t, std::vector<const NodeInfo *>> node_buckets;
	std::unordered_map<uint64_t, std::vector<const Settlement *>> place_buckets; // PLACE_BUCKET squares
	std::unordered_map<uint64_t, std::vector<const town::Lot *>> lot_buckets;
	static constexpr double PLACE_BUCKET = 512.0;
	std::unordered_map<uint64_t, std::vector<const Site *>> site_buckets; // only sites known to have the ground to themselves
	std::unordered_set<uint64_t> settled; // cells whose sites have been checked against every road that could reach them

	// Steps on the way to a cell, each a pure function kept for the next time.
	mutable QuickLock steps_mtx;
	mutable Land::Once motorways_made, laid_made, motorway_plans_made, hub_plans_made; // a motorway asks for the plans of its hubs, never the other way round
	mutable Land::Once raw_made[4], plain_made[4], places_made; // so that no two threads lay out the same roads or streets
	mutable std::unordered_map<uint64_t, NodeInfo> node_cache;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Road>> raw_cache[4], plain_cache[4]; // by direction
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Eased>> eased_cache[4]; // eased_road() by direction
	static void clear_rings(Road &r, bool at_a, bool at_b);
	static void keep_unmoved(Road &r, const Road &raw, const Ease &ease);
	mutable std::unordered_map<uint64_t, double> toil_cache; // edge_toil() by road
	mutable std::unordered_map<uint64_t, bool> built_cache[4]; // edge_exists() by direction
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Settlements>> place_cache;
	mutable std::unordered_map<uint64_t, Hub> hub_cache;
	mutable std::unordered_map<uint64_t, Hub> first_hubs;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const Motorway>> motorway_cache, laid_cache;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const MotorwayPlan>> motorway_plans;
	static int motorway_base(int64_t oi, int64_t oj, int64_t si, int64_t sj, int dir);
	Hub hub_first(int64_t si, int64_t sj) const;
	Hub hub_at(int64_t si, int64_t sj) const;
	bool motorway_wanted(int64_t si, int64_t sj, int dir, Hub &a, Hub &b) const;
	std::shared_ptr<const Motorway> motorway(int64_t si, int64_t sj, int dir) const;
	std::shared_ptr<const Motorway> laid_motorway(int64_t si, int64_t sj, int dir) const; // as if there were no railways
	void level_motorway(Motorway &m) const;
	double laid_height(const Crossing &c, bool railed) const;
	std::vector<std::shared_ptr<const Motorway>> motorways_in(double minx, double minz, double maxx, double maxz, bool laid = false) const;
	std::shared_ptr<const MotorwayPlan> motorway_plan(int64_t si, int64_t sj, int dir) const;
	void plan_motorway(int64_t si, int64_t sj, int dir, MotorwayPlan &out) const;
	void plan_hub(int64_t si, int64_t sj, MotorwayPlan &out) const;
	void plan_piece(const Motorway &m, double d0, double d1, const NodeInfo &a, const NodeInfo &b, const std::vector<Lay> &beside, float limit, int number, MotorwayPlan &out) const;
	void part_shoulders(MotorwayPlan &out) const;
	void plan_slips(const Motorway &m, double d, const NodeInfo ends[2], const NodeInfo &left, const NodeInfo &right, int number, MotorwayPlan &out) const;
	void plan_services(const Motorway &m, double d, const NodeInfo &before, const NodeInfo &after, int number, MotorwayPlan &out) const;
	void finish_road(Road &made, const Motorway &m, int number, MotorwayPlan &out) const;
	static NodeInfo motorway_node(const Motorway &m, int number, double x, double z, double y);
	std::vector<Part> raw_parts(int64_t ci, int64_t cj, int dir) const;
	int part_number(int64_t ci, int64_t cj, int dir, int what, bool starts) const;
	void add_motorways(int64_t ci, int64_t cj, Cell &out) const;
	void bridge_motorways(Road &road, std::vector<double> &y, const std::vector<double> &s, const std::vector<std::shared_ptr<const Motorway>> &near, double gmax) const;
	struct RouteCell; // the bare network of a cell, for finding routes
	mutable std::unordered_map<uint64_t, std::shared_ptr<const RouteCell>> route_cache;
	std::shared_ptr<const RouteCell> route_cell(int64_t ci, int64_t cj) const;
	mutable Land::Once rails_made, courses_made, ways_made;
	mutable std::unordered_map<uint64_t, bool> rail_known; // whether a length of railway is there at all
	mutable std::unordered_map<uint64_t, RailStop> stop_cache;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const RailLine>> rail_cache, course_cache;
	mutable std::unordered_map<uint64_t, std::shared_ptr<const RailWay>> way_cache, calls_cache;

	// Railways (world_rails.cpp)
	void rail_ends(int64_t ti, int64_t tj, int n, int64_t &au, int64_t &av, int64_t &bu, int64_t &bv) const;
	void rail_sides(int64_t u, int64_t v, int64_t (&t)[2][3]) const;
	bool rail_exists(int64_t ti, int64_t tj, int n) const;
	bool rail_claim(const NodeInfo &p, int64_t &ku, int64_t &kv, int &kn) const;
	bool rail_serve(double x, double z, int64_t u, int64_t v, int n, double want_x, double want_z, double keep_from, const RailStop *others, int count, RailStop &out) const;
	void rail_seat(RailStop &s) const;
	RailStop rail_stop(int64_t u, int64_t v) const;
	std::shared_ptr<const RailLine> rail_line(int64_t ti, int64_t tj, int n) const;
	bool rail_leads(int64_t ti, int64_t tj, int n, bool by_b, int more) const;
	int rail_parts(int64_t ti, int64_t tj, int n) const;
	std::shared_ptr<const RailWay> rail_way(int64_t ti, int64_t tj, int n) const;
	std::shared_ptr<const RailWay> find_way(int64_t ti, int64_t tj, int n) const;
	std::shared_ptr<const RailWay> rail_calls(int64_t ti, int64_t tj, int n) const;
	double rail_clash(const Road &r) const;
	std::shared_ptr<const Road> plain_road(int64_t ci, int64_t cj, int dir) const;
	std::shared_ptr<const RailLine> rail_course(int64_t ti, int64_t tj, int n) const;
	std::shared_ptr<const RailLine> make_rail(int64_t ti, int64_t tj, int n) const;
	void rail_heights(RailLine &r) const;
	double rail_gap(double x, double z, double most) const;
	bool rail_in_box(double x, double z, double tx, double tz, double along, double across) const;
	RailPoint rail_near(double x, double z) const;
	void rail_grid(double x0, double z0, double step, int w, int h, int64_t ci, int64_t cj, int dir, std::vector<RailPoint> &out) const;
	void find_crosses(const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, std::vector<RailCross> &out) const;
	static void over_rails(std::vector<RailCross> &crosses, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, double half_width, const std::vector<double> &ground, const std::vector<double> &was, std::vector<double> &y, std::vector<uint8_t> &over);
	void cross_rails(Road &r, const std::vector<std::array<double, 2>> &keep = {}) const;
	static void lift_over(const RailCross &c, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, double half_width, double ramp, std::vector<double> &y, std::vector<uint8_t> &over);
	void cut_rails(int64_t ci, int64_t cj, Cell &out) const;
	bool station_of(int64_t ci, int64_t cj, RailStop &out) const;
	void lay_station(Road &r) const;
	Dictionary station_dict(int64_t ci, int64_t cj, const Cell &cell) const;
	Dictionary station_rank(const Dictionary &station) const;
	static Array rail_dicts(const Cell &cell);
	static Array level_dicts(const Cell &cell);
	static Array cross_dicts(const Road &r);

	static uint64_t key(int64_t a, int64_t b) { return ((uint64_t)(uint32_t)a << 32) | (uint64_t)(uint32_t)b; }

	void fields(double x, double z, Fields &f) const;
	double height_from_fields(double x, double z, const Fields &f, Land::Water *water = nullptr) const;
	NodeInfo node_at(int64_t ci, int64_t cj) const;
	void seat_node(NodeInfo &n) const;
	NodeInfo node_first(int64_t ci, int64_t cj) const;
	NodeInfo place_at(int64_t ci, int64_t cj) const;
	double place_radius(int64_t ci, int64_t cj, const NodeInfo &n) const;
	int road_class(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const;
	bool is_wet(double x, double z, double h) const;
	static void together(size_t count, const std::function<void(size_t)> &work);
	void raw_ahead(std::vector<std::array<int64_t, 3>> want) const;
	RawRoads raw_roads(int64_t ci, int64_t cj) const;
	std::shared_ptr<const Road> raw_road(int64_t ci, int64_t cj, int dir) const;
	bool raw_reaches(int64_t ci, int64_t cj, int dir, double x, double z, double room) const;
	std::shared_ptr<const Settlements> settlements(int64_t ci, int64_t cj) const;
	std::shared_ptr<const Settlement> plan_place(const NodeInfo &middle, int type, double radius, int slot, std::vector<Settlement::Way> ways) const;
	NodeInfo lonely_node(int64_t ci, int64_t cj) const;
	static NodeInfo town_node(const Settlement &s, int i);
	std::unique_ptr<Road> cut_road(const Road &raw, double s0, double s1) const;
	bool has_hamlet(int64_t ci, int64_t cj, int dir) const;
	static void settle_ends(Road &r, double ease);
	void leave_land(Road &r, const std::vector<std::array<double, 2>> &keep = {}) const;
	void add_farms(Road &r) const;
	void make_cell(int64_t ci, int64_t cj, Cell &out) const;
	static double houses_along(const Road &r, const Settlement *s, bool start);
	void town_ground(double x, double z, RoadHit &hit) const;
	void place_query(double x, double z, double base, double widen, RoadHit &hit, double &land) const;
	bool tarmac_here(double x, double z, double margin, Vector3i own, const Vector2i *home) const;
	const NodeInfo *find_node(int64_t ci, int64_t cj, int64_t k) const;
	static Dictionary node_dict(const NodeInfo &n);
	std::unique_ptr<Road> way_out(const Settlement &s, size_t arm) const;
	void settle_lots(Cell &out) const;
	void lot_ground(double x, double z, double widen, bool road_owns, RoadHit &hit) const;
	Dictionary lot_dict(const Settlement &s, const town::Lot &l, const Cell &cell, int64_t ci, int64_t cj, int64_t number) const;
	bool edge_exists(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const;
	bool edge_wanted(int64_t ci, int64_t cj, int dir, NodeInfo &a, NodeInfo &b) const;
	double edge_toil(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b) const;
	static bool worth_building(int cls, bool above, double top, double length);
	void ensure_roads(double minx, double minz, double maxx, double maxz, double reach);
	void settle_cell(int64_t ci, int64_t cj);
	void index_site(const Site &st);
	bool site_is_free(const Road &road, const Site &s) const;
	static bool has_corner(const Road &raw, const Ease &ease);
	static double tightest_bend(const Road &r);
	std::shared_ptr<const Eased> eased_road(int64_t ci, int64_t cj, int dir) const;
	std::unique_ptr<Road> generate_road(int64_t ci, int64_t cj, int dir, const NodeInfo &a, const NodeInfo &b, bool railed = false, const Road *was = nullptr, Ease *ease = nullptr) const;
	void place_site(Road &road) const;
	void place_spots(Road &road) const;
	void site_query(double x, double z, double base, double widen, bool road_owns, RoadHit &hit) const;
	void ensure_cell_locked_free(int64_t ci, int64_t cj);
	void index_cell(const Cell &made);
	void unindex_cell(const Cell &made, std::unique_lock<QuickLock> &lock);
	template <typename Each>
	void each_entry(const Cell &made, Each &&each);
	template <typename Each>
	static void each_site_bucket(const Site &st, Each &&each) {
		double ru = std::fabs(st.ux) * st.half_u + std::fabs(st.vx) * st.half_v + 120.0;
		double rv = std::fabs(st.uz) * st.half_u + std::fabs(st.vz) * st.half_v + 120.0;
		for (int64_t bz = (int64_t)std::floor((st.z - rv) / BUCKET); bz <= (int64_t)std::floor((st.z + rv) / BUCKET); bz++) {
			for (int64_t bx = (int64_t)std::floor((st.x - ru) / BUCKET); bx <= (int64_t)std::floor((st.x + ru) / BUCKET); bx++) {
				each(key(bx, bz));
			}
		}
	}
	const Road *find_road(int64_t ci, int64_t cj, int64_t dir) const;
	struct Wish; // which of several roads close by is meant
	Dictionary pick_road(double x, double z, double max_dist, const Wish *wish);
	// A point on the smooth curve through a road's samples; f counts samples from the start.
	static CurvePoint road_curve(const Road &r, double f);
	static double mouth_at(const Road &r, bool start);
	static std::shared_ptr<TurnFields> new_turn_fields();
	std::shared_ptr<TurnFields> turn_fields = new_turn_fields(); // see world_turns.cpp
	void road_query(double x, double z, double base, double widen, RoadHit &hit) const;
	double height_nolock(double x, double z, double widen, RoadHit *out_hit = nullptr) const;
	// The ground as it is drawn close by: flat triangles, 2 m wide, between exact heights. On a steep
	// bank the exact height can be a metre off them, and small plants would hang in the air.
	// What decides at each corner of the ground whether it is left open for the mouth of a tunnel.
	struct Opening {
		const Road *road = nullptr;
		float along = 0.0f; // samples along that road
		uint8_t portal = 0; // see RoadHit
		bool inner = false; // within the opening's width
		Opening() {}
		explicit Opening(const RoadHit &hit);
	};
	static bool left_open(const Opening &a, const Opening &b, const Opening &c, const Opening &d);
	struct DrawnGround {
		const WorldGen &gen;
		int64_t i0, j0; // in squares of 2 m
		int across; // points in a row
		std::vector<float> heights;
		std::vector<Opening> mouths;
		DrawnGround(const WorldGen &g, double ox, double oz, double size);
		double point(int64_t i, int64_t j);
		double at(double x, double z, double &ny); // ny is 0 where the ground is left open
	};
	bool plant_room(double x, double z, double base, double room, bool tree, bool stone, double &h) const;
	void rows_in(double ox, double oz, double along, double across, int crop, std::vector<Plant> &out) const;
	void plants_in(int lod, int64_t ix, int64_t iz, std::vector<Plant> &out);
	void splat(double x, double z, double h, double ny, const Fields &f, float &rock, float &sand, float &snow, float &dirt) const;
};

} // namespace godot
