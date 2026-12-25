class_name Economy
extends RefCounted
## Every number of the career in one place: what work pays, what things cost, how a drive is judged
## and how one moves up. Only sums, nothing that changes anything, so a test can play it by itself.

const START_MONEY := 1800
const CREDIT_BACK := 0.25 # of every payment, until what is owed is paid back
const CREDIT_MOST := 1500 # for fuel and help; beyond it they are on the house, so that nobody sinks
const CREDIT_FUEL := 0.4 # of a tank that is filled for somebody without money

## Trades whose whole journey has not been proven yet: a player is offered no work for them. Tests have them all.
const CLOSED := ["delivery", "truck", "lorry", "bus"]


static func closed(id: String) -> bool:
	return id in CLOSED and (as_player or not Settings.sandbox)


static var as_player := false # for tests: closed for them as well, without touching a player's files

## What a driver starts with, and what a trade needs: a licence from this level on, for this much.
const LICENCES := {
	"car": {"name": "Car", "price": 0, "level": 1, "about": "Parcels and small loads."},
	"taxi": {"name": "Taxi", "price": 800, "level": 1, "about": "Take passengers through town, by day and by night."},
	"truck": {"name": "Truck", "price": 1000, "level": 2, "about": "Loads in a box truck, from yard to yard."},
	"bus": {"name": "Bus", "price": 1000, "level": 2, "about": "Lines with stops and a timetable."},
	"lorry": {"name": "Lorry and trailer", "price": 1800, "level": 4, "about": "Heavy loads and long roads, with a trailer behind."},
}
## The order trades are shown in: id, name, picture, the vehicle lent for it and the licence it takes.
const TRADES := {
	"delivery": {"name": "Deliveries", "icon": "box", "lend": "hatchback", "licence": "car", "for": ["car", "van", "taxi"]},
	"taxi": {"name": "Taxi", "icon": "taxi", "lend": "taxi", "licence": "taxi", "for": ["taxi"]},
	"truck": {"name": "Truck", "icon": "truck", "lend": "truck", "licence": "truck", "for": ["truck"]},
	"bus": {"name": "Bus", "icon": "bus", "lend": "bus", "licence": "bus", "for": ["bus"]},
}
## Pay in credits: to begin with, and for each kilometre of the way there.
const RATES := {
	"delivery": [64.0, 56.0],
	"taxi": [110.0, 124.0],
	"truck": [340.0, 114.0],
	"lorry": [520.0, 142.0],
	"bus": [260.0, 156.0],
}
const PER_RIDER := 11.0 # a bus ticket
const LENT_SHARE := 0.6 # of the pay, with somebody else's vehicle; the firm pays its fuel and repairs
const AUTO_CUT := 0.5 # of the pay, for the part of the way autodrive did
const HELPER_CUT := 0.15 # for having it parked for you
const FUEL_PRICE := {"petrol": 4.2, "diesel": 4.0, "electric": 1.9} # a litre, or a kWh
## Roads here are short and days are quick, so tanks empty this many times faster than real ones.
const FUEL_PACE := 10.0
const HELP_PRICE := 120
const SERVICE_KM := 220.0 # driven until a service is due
const SERVICE_SHARE := 0.008 # of the price of the vehicle, for a full one
const BREAK_AFTER := 1500.0 # seconds at the wheel until a break does good
const BREAK_LONG := 12.0 # seconds that it takes
const RESTED := 0.05 # more pay for the next job
const FINES := {"speed": 25, "red": 40}
const PRICE_SHARE := 0.1 # credits for what a price in the vehicle's description says
const SELL_SHARE := 0.6
const UPGRADES := {
	"engine": {"name": "Engine", "icon": "flash", "share": [0.10, 0.16, 0.24], "about": "More pull at every speed: 8% for each step."},
	"brakes": {"name": "Brakes", "icon": "handbrake", "share": [0.06, 0.10], "about": "Stops sooner, and again and again."},
	"tyres": {"name": "Tyres", "icon": "wheels", "share": [0.06, 0.10], "about": "More grip in the dry and in the rain."},
	"tank": {"name": "Tank", "icon": "fuel", "share": [0.04, 0.07], "about": "Goes a quarter further on each fill, for each step."},
	"comfort": {"name": "Comfort", "icon": "interior", "share": [0.07, 0.12], "about": "Softer springs and better seats. Passengers and loads forgive more."},
}


## Money as people read it: 12,340 cr.
static func money(n: float) -> String:
	var digits := str(absi(roundi(n)))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(-3)
	return "%s%s%s cr" % ["-" if roundi(n) < 0 else "", digits, out]


# --- Moving up ---

## Experience needed to reach a level.
static func xp_for(level: int) -> int:
	var n := maxi(level - 1, 0)
	return 150 * n + 100 * n * n


static func level_of(xp: int) -> int:
	var l := 1
	while l < 50 and xp >= xp_for(l + 1):
		l += 1
	return l


static func xp_for_job(km: float, stars: float, auto_share: float) -> int:
	return roundi((40.0 + 18.0 * minf(km, 60.0)) * lerpf(0.5, 1.1, clampf((stars - 1.0) / 4.0, 0.0, 1.0)) * (1.0 - AUTO_CUT * clampf(auto_share, 0.0, 1.0)))


# --- What things cost ---

static func vehicle_price(id: String) -> int:
	var s := VehicleSpecs.get_spec(id)
	return roundi(float(s.get("price", PRICES.get(id, 40000))) * PRICE_SHARE * (SECOND_HAND if id == "bus" else 1.0) / 50.0) * 50


const PRICES := {"hatchback": 21000, "coupe": 44000, "supercar": 230000, "sedan_ev": 64000, "pickup": 42000, "truck": 72000, "muscle": 51000, "suv": 69000}


static func upgrade_price(id: String, part: String, step: int) -> int:
	var shares: Array = UPGRADES[part]["share"]
	if step < 1 or step > shares.size():
		return 0
	return maxi(roundi(vehicle_price(id) * float(shares[step - 1]) / 10.0) * 10, 40)


static func upgrade_steps(part: String) -> int:
	return (UPGRADES[part]["share"] as Array).size()


## What a vehicle and all that was put into it would bring. The one given at the start is worth little.
static func sell_price(id: String, fitted: Dictionary, given: bool) -> int:
	if given:
		return 250
	var all := float(vehicle_price(id))
	for part: String in fitted:
		if UPGRADES.has(part):
			for step in range(1, int(fitted[part]) + 1):
				all += upgrade_price(id, part, step) * 0.6
	return roundi(all * SELL_SHARE / 10.0) * 10


static func licence_of(id: String) -> String:
	var s := VehicleSpecs.get_spec(id)
	return String(s.get("licence", "truck" if id == "truck" else "car"))


static func category_of(id: String) -> String:
	var s := VehicleSpecs.get_spec(id)
	return String(s.get("category", {"truck": "truck", "pickup": "van"}.get(id, "car")))


## Whether a vehicle suits a trade.
static func suits(id: String, trade: String) -> bool:
	return (TRADES[trade]["for"] as Array).has(category_of(id))


# --- What work pays ---

## The pay agreed on before setting off. factor is for the kind of job: at night, fragile, urgent ...
static func pay_for(trade: String, km: float, factor: float = 1.0) -> int:
	var r: Array = RATES[trade]
	return roundi((float(r[0]) + float(r[1]) * maxf(km, 0.3)) * factor)


## Everything that happens to the pay at the end of a job. facts:
## pay (agreed), stars (1..5), tip (true if people tip), bonus, lent, helped, auto (share 0..1), repairs, fuel, fines.
## Returns {lines: [[words, credits], ...], total}. Whatever goes wrong, a job never costs money.
static func settle(facts: Dictionary) -> Dictionary:
	var lines: Array = []
	var pay := float(facts.get("pay", 0))
	var sum := pay
	lines.append([String(facts.get("pay_name", "Pay")), roundi(pay)])
	var stars := float(facts.get("stars", 4.0))
	var quality := quality_share(stars)
	if bool(facts.get("tip", false)):
		var tip := roundi(pay * tip_share(stars))
		if tip > 0:
			lines.append(["Tip", tip])
			sum += tip
	elif quality != 0.0:
		var extra := roundi(pay * quality)
		lines.append(["Good work" if extra > 0 else "Not so well done", extra])
		sum += extra
	var bonus := roundi(float(facts.get("bonus", 0)))
	if bonus != 0:
		lines.append([String(facts.get("bonus_name", "Extra")), bonus])
		sum += bonus
	var auto := clampf(float(facts.get("auto", 0.0)), 0.0, 1.0)
	if auto > 0.02:
		var cut := roundi(sum * auto * AUTO_CUT)
		lines.append(["Autodrive, %d%% of the way" % roundi(auto * 100.0), -cut])
		sum -= cut
	if bool(facts.get("helped", false)):
		var cut := roundi(sum * HELPER_CUT)
		lines.append(["Parked for you", -cut])
		sum -= cut
	if bool(facts.get("lent", false)):
		var cut := roundi(sum * (1.0 - LENT_SHARE))
		lines.append(["Share for the lent vehicle", -cut])
		sum -= cut
	var most := maxf(sum * 0.5, 0.0) # what mistakes may cost at the most
	for pair: Array in [["fines", "Fines"], ["repairs", "Repairs"]]:
		var cost := roundi(minf(float(facts.get(pair[0], 0)), most))
		if cost > 0 and not (pair[0] == "repairs" and bool(facts.get("lent", false))):
			lines.append([pair[1], -cost])
			sum -= cost
			most -= cost
	return {"lines": lines, "total": maxi(roundi(sum), 0)}


## Tips: nothing below three stars, up to a fifth for a perfect drive.
static func tip_share(stars: float) -> float:
	return 0.2 * pow(clampf((stars - 3.0) / 2.0, 0.0, 1.0), 1.4)


## Where nobody tips: up to a tenth more or a quarter less.
static func quality_share(stars: float) -> float:
	return clampf((stars - 4.0) * 0.1, 0.0, 0.1) if stars >= 4.0 else maxf((stars - 4.0) * 0.09, -0.25)


## A rating moves a little with every job, faster while it is new.
static func new_rating(old: float, count: int, stars: float) -> float:
	return clampf(lerpf(old, stars, maxf(0.12, 1.0 / (count + 3.0))), 1.0, 5.0)


## Better rated drivers are offered better work.
static func rating_factor(stars: float) -> float:
	return 1.0 + clampf((stars - 4.0) * 0.12, -0.12, 0.12)


## How well one is known in a trade: 0 new, 1 known, 2 trusted, 3 a first choice.
const STANDING := ["New here", "Known", "Trusted", "First choice"]
const STANDS := [[0, 0.0], [4, 3.4], [15, 3.8], [40, 4.2]] # jobs done, and stars


static func standing(jobs: int, stars: float) -> int:
	var out := 0
	for i in STANDS.size():
		if jobs >= int(STANDS[i][0]) and stars >= float(STANDS[i][1]):
			out = i
	return out


static func standing_factor(s: int) -> float:
	return 1.0 + 0.025 * clampi(s, 0, 3)


## What it still takes to be better known, in words. "" at the top.
static func standing_next(jobs: int, stars: float) -> String:
	var s := standing(jobs, stars)
	if s >= STANDS.size() - 1:
		return ""
	var want: Array = STANDS[s + 1]
	if jobs < int(want[0]):
		return "%s after %d more" % [STANDING[s + 1], int(want[0]) - jobs]
	return "%s from %.1f stars" % [STANDING[s + 1], float(want[1])]


const SECOND_HAND := 0.6 # nobody could ever pay for a new bus

## What a service costs. wear: 0 as new, 1 due.
static func service_price(id: String, wear: float) -> int:
	return maxi(roundi(vehicle_price(id) * SERVICE_SHARE * clampf(wear, 0.0, 1.3) / 5.0) * 5, 20)


## Every filling station has its own price: up to a tenth less or more than the usual.
static func fuel_price(kind: String, at: Dictionary) -> float:
	return float(FUEL_PRICE[kind]) * (1.0 + (float(absi(hash(["price", at.get("id", Vector3i.ZERO)])) % 21) - 10.0) / 100.0)


## What a knock costs to put right, for one's own vehicle.
static func repair_cost(id: String, strength: float) -> int:
	return roundi(clampf(strength - 1.0, 0.0, 12.0) * (4.0 + vehicle_price(id) * 0.0012))


# --- How a drive was ---

## Stars for a drive, 1 to 5, and in what words. facts: comfort 0..1, speeding (times), reds, knocks (strength
## in all), late (0 on time .. 1 very late), care (0..1, how whole the load is, 1 if there is none), wish (-1, 0, 1).
static func stars_for(facts: Dictionary) -> float:
	var s := 5.0
	s -= (1.0 - clampf(float(facts.get("comfort", 1.0)), 0.0, 1.0)) * 2.2
	s -= minf(float(facts.get("speeding", 0)) * 0.3, 1.2)
	s -= minf(float(facts.get("reds", 0)) * 0.5, 1.2)
	s -= minf(float(facts.get("knocks", 0.0)) * 0.13, 2.0)
	s -= clampf(float(facts.get("late", 0.0)), 0.0, 1.0) * 1.5
	s -= (1.0 - clampf(float(facts.get("care", 1.0)), 0.0, 1.0)) * 2.5
	s += float(facts.get("wish", 0)) * 0.4
	return clampf(s, 1.0, 5.0)


static func star_words(stars: float) -> String:
	if stars >= 4.8:
		return "Perfect"
	if stars >= 4.2:
		return "Very good"
	if stars >= 3.4:
		return "Good"
	if stars >= 2.4:
		return "All right"
	return "A rough one"
