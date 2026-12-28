// The parts buildings are put together from: windows, doors, shop fronts, balconies, roofs and
// chimneys. Each knows how to make itself close to (lod 0), across town (1) and on the skyline (2).
#pragma once

#include "kit_mesh.h"

#include <string>

namespace kit {

// Kinds of window: size and how it is divided. The shader has the same table (see BuildingKit::window_table).
struct Window {
	const char *name;
	float w, h, sill, depth; // metres; w of 0 fills its bay, h of 0 its storey
	float cols, rows, bar, frame; // panes across and up, and how thick the wood or metal between is
	float room, lit, curtain, blind; // what is behind it, how many are lit in the evening, how many have curtains or blinds
	float spandrel, tint, kind, spare; // solid strip at its foot, how dark the glass, 0 casement 1 sash 2 fixed
};
enum WindowKind : uint8_t {
	W_SASH, W_SASH_SMALL, W_CASEMENT, W_CASEMENT_WIDE, W_FRENCH, W_MODERN, W_RIBBON, W_PUNCHED, W_CURTAIN, W_CURTAIN_DARK,
	W_SMALL, W_BATH, W_DORMER, W_FACTORY, W_SCHOOL, W_PATIO, W_BALCONY, W_HOTEL, W_STRIP, W_WARD, W_BAY, W_TALL, W_COUNT,
};
extern const Window WINDOWS[W_COUNT];
enum Room { ROOM_HOME = 0, ROOM_OFFICE = 1, ROOM_HOTEL = 2, ROOM_SCHOOL = 3, ROOM_WARD = 4, ROOM_WORKS = 5, ROOM_STAIR = 6 };
enum FrameColour : uint8_t { F_WHITE = 0, F_DARK = 1, F_WOOD = 2, F_CREAM = 3 };

// Small loose things, drawn as instances so that they can be knocked over.
enum Prop { P_BIN, P_CHAIR, P_TABLE, P_BOARD, P_WHEELIE, P_BICYCLE, P_POT, P_CRATE, P_PARASOL, P_CONE, P_STOOL, P_NEWS, P_COUNT };

struct Out {
	Mesher solid, cut, glass;
	Mesher loose; // close by only: what stands by itself on the ground, which throws its own exact shadow
	std::vector<float> boxes; // middle, turn, size: seven numbers each
	std::vector<float> doors; // place and the way it faces: four
	std::vector<float> benches; // the ground at the middle and the way a sitter faces: four
	std::vector<float> lights; // place, colour, reach: seven
	std::vector<float> props; // kind, place, turn, chance: six
	std::vector<float> trees; // place, size, kind: five
	std::vector<float> cars; // where one may be parked at home: place, turn, two chances: six
	std::vector<float> drives; // each from the garage to the road: where it starts and where it ends, six
	std::vector<Vector3> faces; // ground made for wheels
	bool unseen = false; // only throws the shadows of the others: without what is too thin for a clean one
	uint64_t dice = 0; // how the buildings' dice stood at the end: the same at every distance
};

struct Site {
	Out &out;
	Mesher &m;
	Mesher &cut;
	Frame f; // the middle of the lot at ground level: right along the street, out towards it
	float w, d;
	int lod, style;
	Rng rng;
	Rng own; // for what must be the same at every distance
	bool left = false, right = false; // a neighbour stands wall to wall there
	uint8_t seed;
	int use = 0, district = 0; // district: see town::District
	bool old_quarter() const { return district == 4; }
	bool middle() const { return district == 2 || district == 3; }
	bool works() const { return district == 7; }
	float foot = 0.0f; // stands alone on uneven ground: how far its foundations go down, and no garden
	float fl = 0.0f, fm = 0.0f, fr = 0.0f; // the pavement at its two front corners and between them, against the level of the lot
	bool kerbside = false; // stands on the pavement itself
	float face = -1e9f; // where the front of the building is: what lies before it follows the ground (see lie)
	std::vector<float> extra; // bays or spaces of a facility: x, y, z, yaw, w, d in the lot's own measure

	Site(Out &o, const Frame &frame, float width, float depth, int p_lod, int p_style, uint64_t s, bool street = false) :
			out(o), m(street && p_lod == 0 ? o.loose : o.solid), cut(o.cut), f(frame), w(width), d(depth), lod(p_lod), style(p_style), rng(s), own(s ^ 0x5bd1e995u) {
		seed = (uint8_t)(1 + rng.i(254));
		m.seed = seed;
		cut.seed = seed;
		out.loose.seed = seed;
	}
	// The real ground of the lot and before it, for drives (see WorldGen::lay_of_lot). Empty far away.
	std::vector<float> lay;
	float under(float u, float n) const; // the ground against the level of the lot
	float edge(float u, int which) const; // height at the back of the pavement, on the kerb, below it, in the lane
	float reach(float u, bool pavement) const; // how far out the pavement or the carriageway begins, or 1e6
	std::vector<Vector3> laid; // faces for wheels that lie on the ground already
	// A strip of paving from the building to the road that lies on the ground. A car may stand on it between
	// stand0 and stand1, where it is made flat: gives back whether the ground there allows it.
	bool drive(float u0, float u1, float n0, const Paint &pt, bool wheels, float stand0 = 0.0f, float stand1 = 0.0f);
	std::vector<std::pair<size_t, size_t>> settled; // corners in m that know the slope of the ground already
	int small = 0, middling = 0; // how many times Keep has set the dice aside, by kind
	bool near() const { return lod == 0; }
	// Something to bump into, given in a frame: middle of its foot, size.
	void solid_box(const Frame &w, float u0, float v0, float n0, float u1, float v1, float n1);
	void prop(int kind, const Vector3 &at, float yaw);
	void light(const Vector3 &at, Color c, float reach);
	void door(const Frame &w, float u);
	void seat(const Frame &w); // a bench that people can walk to
	void tree(const Vector3 &at, float size, int kind);
	// How far the ground there is above the level of the lot: near the street it runs up or down to the pavement.
	float lie(float u, float n) const;
	float lie_at(const Vector3 &p) const { return lie((p - f.o).dot(f.r), (p - f.o).dot(f.n)); }
	bool slopes() const { return std::fabs(fl) > 0.03f || std::fabs(fm) > 0.03f || std::fabs(fr) > 0.03f; }
	// A thin slab of paving from the building to the street, cut up where the ground bends.
	void paving(float u0, float n0, float u1, float n1, float v, const Paint &pt);
	// Ground for wheels: a level piece, drawn and solid.
	void ground(const Frame &w, float u0, float n0, float u1, float n1, float v, const Paint &pt);
};

// Stands at the head of whatever is built at some distances only: throws other dice while it lasts, and gives the
// building its own back, so that a house does not change when it comes closer. close is for what only the nearest have.
struct Keep {
	Site &s;
	Rng was;
	int middling;
	bool close;
	Keep(Site &site, bool only_near) :
			s(site), was(site.rng), middling(site.middling), close(only_near) {
		s.rng.s ^= Rng((uint64_t)(close ? ++s.small + 7000 : ++s.middling)).next();
	}
	~Keep() {
		s.rng = was;
		if (close) {
			s.middling = middling;
		}
	}
	Keep(const Keep &) = delete;
	Keep &operator=(const Keep &) = delete;
};

float yaw_of(const Vector3 &n);

// How the walls of one building look.
struct Facade {
	Paint wall = Paint(BRICK_RED);
	Paint trim = Paint(RENDER, hex(0xe8e2d2));
	uint8_t win = W_SASH;
	uint8_t frame = F_WHITE;
	int surround = 0; // 0 none, 1 flat band all round, 2 lintel, 3 lintel with a hood, 4 brick lintel
	bool sill = true;
	int shutters = 0; // 0 none, 1 beside each window
	Color shutter = hex(0x4a5d4a);
	float flowers = 0.0f; // share of windows with a box of flowers
	float units = 0.0f; // share with an air conditioner
	float awnings = 0.0f;
};

struct Opening {
	float u0, v0, u1, v1;
};

uint8_t window_code(const Facade &f);
// A band of wall one storey high with holes in it.
void band(Site &s, const Frame &w, float u0, float v0, float u1, float v1, const std::vector<Opening> &holes, const Paint &pt, float ao_low = 1.0f, float ao_high = 1.0f);
void reveal(Site &s, const Frame &w, const Opening &o, float depth, const Paint &pt, bool floor = true);
// Rows and columns of the same window, with the wall round them. Its foot is at v0.
void windows(Site &s, const Frame &w, float u0, float v0, int nx, int ny, float bay, float storey, const Facade &f, float ao_low = 1.0f);
// Glass and frame of one window at a hole already made.
void one_window(Site &s, const Frame &w, const Opening &o, float depth, uint8_t kind, uint8_t frame, uint8_t extra_seed = 0);
void dress_window(Site &s, const Frame &w, const Opening &o, const Facade &f);
enum DoorKind { D_PANEL, D_GLAZED, D_GRAND, D_GLASS, D_SERVICE, D_BARN };
void door(Site &s, const Frame &w, const Opening &o, int kind, Color c, float depth = 0.16f, float fanlight = 0.0f);
void garage_door(Site &s, const Frame &w, const Opening &o, Color c, bool roller);
void roller_door(Site &s, const Frame &w, const Opening &o, Color c);
// A whole wall of a building: bays worked out from its length. blank leaves it without windows.
void wall(Site &s, const Frame &w, float len, float v0, int floors, float storey, float want_bay, const Facade &f, float below = 0.0f, bool blank = false);

// What stands along one storey: windows of a kind, or doors.
struct Item {
	float at; // middle, metres along the wall
	int door = -1; // a DoorKind, or -1 for a window
	int win = -1; // a WindowKind, or -1 for the building's own
	float w = 1.0f, h = 2.1f, fan = 0.0f;
	Color c = Color(0.1f, 0.1f, 0.1f);
};
void storey(Site &s, const Frame &w, float u0, float u1, float v0, float height, const Facade &f, const std::vector<Item> &items, float ao_low = 0.75f);
void bay_window(Site &s, const Frame &w, float at, float v0, float width, float deep, int floors, float height, const Facade &f, const Paint &roof);
void steps(Site &s, const Frame &w, float at, float width, float v0, const Paint &pt);
void by_the_door(Site &s, const Frame &w, float u, bool homes, float v = 0.0f);
void basement(Site &s, const Frame &w, float u, float wide, float deep, float v);

struct Shopfront {
	int inside = 0, sign = 0;
	Color paint = hex(0x203028);
	int look = 0; // 0 wooden and old, 1 plain modern, 2 wide glass
	bool awning = false;
	Color cloth = hex(0xa03028);
	float height = 3.6f;
	bool door_left = false;
};
void shopfront(Site &s, const Frame &w, float u0, float u1, const Shopfront &shop, const Paint &wall);
void sign(Site &s, const Frame &w, float u0, float v0, float u1, float v1, float out, int number);
void awning(Site &s, const Frame &w, float u0, float u1, float v, float reach, Color cloth, bool stripes);

enum RailKind { R_BARS, R_WROUGHT, R_GLASS, R_SOLID, R_TIMBER };
void railing(Site &s, const Frame &w, float u0, float u1, float v, float out, float h, int kind, Color c);
void balcony(Site &s, const Frame &w, float u0, float u1, float v, float depth, int kind, const Paint &slab, Color c);

// Roofs over a rectangle in the frame: u0..u1 across, n0..n1 deep, eaves at v.
struct Roof {
	Paint top = Paint(SLATE);
	float pitch = 0.75f, eave = 0.35f, verge = 0.18f;
	Paint edge = Paint(PLAIN, hex(0xf0ede4), GLOSS); // boards and gutter
	Color gutter = hex(0x2a2c2e);
	bool gutters = true;
	float thick = 0.16f;
};
float gable_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, bool along, const Roof &r, const Paint &wall);
float hip_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, const Roof &r);
float mansard_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, const Roof &r, float h, const Facade &f, bool sides);
// A flat roof behind a parapet.
// The four corners of a rectangle, in order for moulding().
// A side of a building that nothing stands against, k being which one: a few windows over one another, a pipe,
// meters and vents. first is the height of the ground floor. The choice is the same at every distance.
// A picture painted on a bare wall, or ivy grown up it.
void wall_picture(Site &s, const Frame &w, float len, float v0, float v1, int number);
void ivy(Site &s, const Frame &w, float u0, float u1, float v1, int salt);
void stair_shaft(Site &s, const Frame &L, float u, float n0, float n1, float v0, float top, const Paint &wall_paint);
void open_side(Site &s, const Frame &w, float len, float v0, float first, int floors, float storey, const Facade &f, int k);
// The ground floor of a modern building's side: high windows and louvres.
// What hangs on the side of a building: a downpipe, meter boxes, vents.
void wall_things(Site &s, const Frame &w, float len, float v0, float first, int floors, float each, int salt, const Paint &face);
// Something to see on the upper part of a wall without windows, where the next house may be lower.
void party_wall(Site &s, const Frame &w, float len, float v0, float v1, const Facade &f, int k);
void service_side(Site &s, const Frame &w, float len, float height, const Paint &wall, int k);
// Whether a chimney runs up the outside of that wall, and the chimney, once the height of the ridge is known.
// Without one there is a window to the attic. top is where the gable begins.
bool has_stack(const Site &s, int k);
void gable_end(Site &s, const Frame &w, float len, float top, float ridge, const Facade &f, int k);

std::vector<Vector2> plan_of(float u0, float n0, float u1, float n1);
void flat_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, float parapet, const Paint &wall, const Paint &cope, const Paint &top = Paint(FELT));
void shed_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, float rise, const Roof &r, const Paint &wall);
void dormer(Site &s, const Frame &w, float u, float v, float out, float back, const Roof &r, const Facade &f, float pitch);
void chimney(Site &s, const Frame &w, float u, float n, float v0, float v1, const Paint &pt, int pots, bool across);
// Things on flat roofs: plant, tanks, vents, aerials, stair heads.
void roof_plant(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, int kind);
void aerial(Site &s, const Vector3 &at, float h, int kind);

// Outlines (kit_crowns.cpp).
void dome(Site &s, const Vector3 &foot, float r, const Paint &skin, const Paint &trim, bool lantern);
void turret(Site &s, const Frame &w, float u, float n, float r, float v0, float v1, int floors, float storey_h, const Facade &f, int cap, const Paint &skin); // cap: 0 cone, 1 dome, 2 onion
void street_gable(Site &s, const Frame &L, float c, float wide, float n1, float deep, float v, const Facade &f, const Roof &roof, int kind); // 0 steps, 1 curves, 2 plain
float set_back(Site &s, const Frame &L, float u0, float n0, float u1, float n1, float v, int floors, const Facade &f, bool left, bool right);
void round_walls(Site &s, const Frame &L, float u, float n, float r, int sides, float v0, int floors, float storey_h, float bay, const Facade &f, float turn);
void round_deck(Site &s, const Frame &L, float u, float n, float r, int sides, float v, float parapet, const Paint &wall_paint, const Paint &top, float turn);
void mast(Site &s, const Vector3 &q, float h);
float crown(Site &s, const Frame &L, float u0, float n0, float u1, float n1, float v, int kind, const Facade &f, int sign_no);

// Four walls of a box as frames: front, right, back, left. Each starts at its lower left corner.
Frame side_of(const Frame &w, float u0, float n0, float u1, float n1, int which);

// Outdoors.
void hedge(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h);
void fence(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h, int kind, Color c, bool solid = true);
void low_wall(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h, const Paint &pt, const Paint &cope);
void bush(Site &s, const Vector3 &at, float r, bool flowers);
void parked_line(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float width = 0.1f, Color c = Color(0.36f, 0.36f, 0.34f));
void letters(Site &s, const Frame &w, float u, float v, float h, int number);
void clock_face(Site &s, const Frame &w, float r);

// Street furniture, standing in a frame whose out direction faces the street.
void bench(Mesher &m, const Frame &w, int look);
void bollard(Mesher &m, const Vector3 &at, int look);
void planter(Site &s, const Frame &w, float len, float deep, float h, const Paint &pt);
void street_lamp(Out &o, const Frame &w, int look, float height, float reach, int lod);
void flagpole(Site &s, const Vector3 &at, float h, Color a, Color b);
void bus_shelter(Site &s, const Frame &w, float len);
void bus_flag(Site &s, const Vector3 &at, float yaw);
void bicycle_stand(Site &s, const Frame &w, int n);
void post_box(Mesher &m, const Frame &w, int look);
void phone_box(Site &s, const Frame &w, int look);
void kiosk(Site &s, const Frame &w, int look);
void billboard(Site &s, const Frame &w, float len, float h, float up, int number);
void advert_pillar(Site &s, const Frame &w, int number);
void hydrant(Mesher &m, const Vector3 &at, Color c);
void cabinet(Mesher &m, const Frame &w, Color c);
void prop_mesh(Mesher &m, Mesher &cut, int kind);
void scaffolding(Site &s, const Frame &w, float len, float h);
void taxi_sign(Site &s, const Frame &q);
void lamp_low(Site &s, const Vector3 &at, float h, int look);

// One side of a street: what stands on the pavement between the kerb and the houses.
struct StreetSide {
	std::vector<Vector3> kerb; // points along the kerb
	std::vector<Vector3> away; // from the road, level, one for each point
	float s0 = 0.0f; // metres along the street at the first point
	float pave = 2.0f;
	int district = 0, side = 1;
	float length = 1e9f; // of the whole street, to keep clear of its ends
	std::vector<float> clear; // stretches with nothing on them: from, to, metres along the street
	std::vector<float> view; // the same, with nothing tall: from there drivers read a road sign
	uint64_t seed = 0; // the same for every piece of one street
};
void furnish_street(Site &s, const StreetSide &st);

// Whole places, by use (kit_homes.cpp, kit_city.cpp, kit_places.cpp).
enum Use {
	U_HOUSE, U_SEMI, U_TERRACE, U_FLATS, U_SHOP, U_OFFICE, U_TOWER, U_SCHOOL, U_CHURCH, U_HOSPITAL, U_STATION, U_HOTEL, U_HALL,
	U_STADIUM, U_FACTORY, U_WAREHOUSE, U_BARN, U_PARK, U_SQUARE, U_CAR_PARK, U_FUEL, U_BUS_STOP, U_BUS_DEPOT, U_TAXI_RANK,
	U_DEPOT, U_PARKING, U_CAFE, U_SERVICES, U_FARMHOUSE, U_LODGE, U_PITS, U_SHED, U_PLATFORMS, U_COUNT,
};
extern const char *USE_NAMES[U_COUNT];
void build_house(Site &s, bool semi, bool farm);
void build_terrace(Site &s);
void build_barn(Site &s);
void build_lodge(Site &s);
void build_pits(Site &s);
void build_shed(Site &s);
void build_flats(Site &s);
void build_shop(Site &s);
void build_office(Site &s);
void build_tower(Site &s);
void build_hotel(Site &s);
void build_cafe(Site &s);
void build_school(Site &s);
void build_church(Site &s);
void build_hospital(Site &s);
void build_station(Site &s);
void build_hall(Site &s);
void build_stadium(Site &s);
void build_factory(Site &s);
void build_warehouse(Site &s);
void build_park(Site &s);
void build_square(Site &s);
void build_car_park(Site &s);
void build_fuel(Site &s);
void build_bus_stop(Site &s);
void build_bus_depot(Site &s);
void build_taxi_rank(Site &s);
void build_depot(Site &s);
void build_parking(Site &s);
void build_services(Site &s);
void build_platforms(Site &s); // kit_rail.cpp

// The ways of building of the six regions (kit_homes.cpp).
Facade home_look(Site &s, Roof &roof, bool rich);
Facade city_look(Site &s, int &manner); // manner: 0 classical, 1 plain old, 2 modern
Paint paving_of(Site &s);
Paint garden_wall_of(Site &s, Paint &cope);
Color door_colour(Rng &rng);
Color cloth_colour(Rng &rng);

} // namespace kit
