class_name LotUse
extends RefCounted
## What a building lot, a block or a facility is for. Kept in step with town::Use in native/src/world/world_town.h.

const HOUSE := 0
const TERRACE := 1
const FLATS := 2
const SHOP := 3
const OFFICE := 4
const TOWER := 5
const SCHOOL := 6
const CHURCH := 7
const HOSPITAL := 8
const STATION := 9
const HOTEL := 10
const HALL := 11
const STADIUM := 12
const FACTORY := 13
const WAREHOUSE := 14
const BARN := 15
const PARK := 16
const SQUARE := 17
const CAR_PARK := 18
const FUEL := 19
const BUS_STOP := 20
const BUS_DEPOT := 21
const TAXI_RANK := 22
const DEPOT := 23
const CAFE := 24
const SERVICES := 25
# Blocks only.
const GARDEN := 26 # the inside of a block, behind the houses
const WOOD := 27 # too steep or too wet to build on

## The kinds of facility by name, as used in Places and Navigator.
const KINDS := {
	"fuel": FUEL, "bus_stop": BUS_STOP, "bus_depot": BUS_DEPOT, "taxi_rank": TAXI_RANK, "depot": DEPOT,
	"parking": CAR_PARK, "station": STATION, "hospital": HOSPITAL, "cafe": CAFE, "services": SERVICES,
}
const DISTRICTS := ["open country", "village", "town centre", "city centre", "old quarter", "apartments", "suburb", "industry", "farm"]


static func kind_name(use: int) -> String:
	for name: String in KINDS:
		if KINDS[name] == use:
			return name
	return ""


## Whether people live or work there, so that a taxi may be called to it.
static func has_address(use: int) -> bool:
	return use <= HALL or use == CAFE or use == FACTORY
