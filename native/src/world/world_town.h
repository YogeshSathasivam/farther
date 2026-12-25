// Plans one settlement: its streets, junctions, blocks, building lots and
// facilities, and the level of the ground they stand on. Knows nothing of Godot.
// The plan is a pure function of what is handed in.
//
// Streets are made by dividing: the roads that arrive from outside and the edge
// of the settlement form a plane map; rings and then ever smaller streets split
// its faces until the blocks have the size that their district asks for. So no
// two streets can overlap, and every block is a closed ring.
#pragma once

#include <cstdint>
#include <functional>
#include <vector>

namespace town {

struct Pt {
	double x = 0.0, z = 0.0;
};

// How a street is divided across. Distances in metres, for each side unless said otherwise.
struct Section {
	int lanes = 1; // each way
	double lane = 3.0;
	double median = 0.0; // the whole of the middle strip
	double edge = 0.25; // from the last lane to the kerb or the parking strip
	double park = 0.0, pave = 0.0;
	double limit = 50.0; // km/h
	double half() const { return median * 0.5 + lanes * lane + edge; }
	double wide() const { return half() + park + pave; }
};

enum District {
	OPEN = 0,
	VILLAGE = 1,
	TOWN_CENTRE = 2,
	CITY_CENTRE = 3,
	OLD = 4,
	FLATS = 5,
	SUBURB = 6,
	INDUSTRY = 7,
	FARM = 8,
};

enum Control {
	GIVE_WAY = 0,
	PRIORITY = 1,
	SIGNALS = 2,
	ROUNDABOUT = 3,
	MERGE = 4,
};

// Kept in step with game/world/lot_use.gd.
enum Use {
	HOUSE = 0,
	TERRACE = 1,
	APARTMENTS = 2,
	SHOP = 3,
	OFFICE = 4,
	TOWER = 5,
	SCHOOL = 6,
	CHURCH = 7,
	HOSPITAL = 8,
	STATION = 9,
	HOTEL = 10,
	HALL = 11,
	STADIUM = 12,
	FACTORY = 13,
	WAREHOUSE = 14,
	BARN = 15,
	PARK = 16,
	SQUARE = 17,
	CAR_PARK = 18,
	FUEL = 19,
	BUS_STOP = 20,
	BUS_DEPOT = 21,
	TAXI_RANK = 22,
	DEPOT = 23,
	CAFE = 24,
	SERVICES = 25,
	GARDEN = 26, // the inside of a block
	WOOD = 27, // too steep or too wet to build on
};

// A road from outside, from the middle of the settlement outwards.
struct Arm {
	std::vector<double> x, z, s;
	std::vector<float> y;
	int cls = 1;
	double reach = 0.0; // metres of it that lie inside
};

struct Input {
	uint64_t seed = 0;
	double x = 0.0, z = 0.0, y = 0.0;
	int type = 1; // 1 village, 2 town, 3 city
	double radius = 200.0;
	int style = 0;
	std::vector<Arm> arms;
	std::function<double(double, double)> height; // natural ground
	std::function<bool(double, double, double)> wet; // whether water stands or runs here
};

struct ArmRef {
	int street = -1; // or
	int arm = -1, piece = -1; // a piece of a road from outside, counted from the middle
	bool starts = true; // whether it runs away from here
	double angle = 0.0;
	double half = 3.0, wide = 5.0; // to the kerb of the parking strip, to the back of the pavement
};

struct Junction {
	double x = 0.0, z = 0.0, y = 0.0;
	double gx = 0.0, gz = 0.0; // slope of its surface
	double radius = 10.0;
	double ring = 0.0; // roundabouts: radius of the middle of its lane
	int control = GIVE_WAY;
	int district = OPEN;
	bool dead_end = false;
	std::vector<ArmRef> arms; // in order round it
};

struct Street {
	int a = -1, b = -1;
	std::vector<double> x, z;
	std::vector<float> y, bank;
	Section sec;
	int rank = 3; // 0 road from outside, 1 ring road, 2 collector, 3 street, 4 lane
	int district = OPEN;
	int name = 0;
};

// A length of a road from outside, between two junctions of the settlement.
struct Piece {
	double s0 = 0.0, s1 = 0.0;
	int a = -1, b = -1; // a is the end nearer the middle
	Section sec;
	int district = OPEN;
};

struct Lot {
	double x = 0.0, z = 0.0, y = 0.0;
	double front_l = 0.0, front_m = 0.0, front_r = 0.0; // the pavement before its two front corners and its middle, against y: left and right seen from the street
	double yaw = 0.0; // the way the front faces
	double w = 10.0, d = 10.0;
	int use = HOUSE;
	uint32_t seed = 0;
	int street = -1, arm = -1, piece = -1;
	double along = 0.0; // from the start of the street, or of the piece at the middle's end
	int side = 1; // 1 to the right of the way the street runs, or of the way out along an arm
	int block = -1;
	int district = OPEN;
	int kind = -1; // facilities: the same as use, bus stops and ranks included
};

struct Block {
	std::vector<Pt> outline;
	int use = GARDEN;
	uint32_t seed = 0;
	int district = OPEN;
};

// Height of the ground in and around the settlement, and how far it holds sway.
struct Ground {
	double x0 = 0.0, z0 = 0.0, step = 12.0;
	int w = 0, h = 0;
	std::vector<float> y, share;
	bool at(double x, double z, double &height, double &how_much) const;
};

struct Plan {
	std::vector<Junction> nodes; // the first is the middle
	std::vector<Street> streets;
	std::vector<std::vector<Piece>> pieces; // for each arm, from the middle outwards
	std::vector<Lot> lots;
	std::vector<Lot> facilities;
	std::vector<Block> blocks;
	Ground ground;
	double extent = 0.0; // no part of it is further from the middle than this
};

void shape_junction(Junction &j, double corner);
void ease_profile(std::vector<double> &y, const std::vector<double> &at, size_t ia, size_t ib);

Plan plan(const Input &in);

} // namespace town
