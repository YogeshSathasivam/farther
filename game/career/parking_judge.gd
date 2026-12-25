class_name ParkingJudge
extends RefCounted
## Compares how something stands with where it should stand. Everything is level: heights do not matter.


## body: the vehicle or trailer. goal: the middle of its place, facing the way it should face; either: both ways are right.
## Returns {ahead, side (metres off, in the place), angle (degrees), off (metres)}.
static func compare(body: Transform3D, goal: Transform3D, either: bool = false) -> Dictionary:
	var fwd := _flat(-goal.basis.z)
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var rel := body.origin - goal.origin
	var now := _flat(-body.basis.z)
	var angle := rad_to_deg(atan2(now.dot(right), now.dot(fwd)))
	if either and absf(angle) > 90.0:
		angle = wrapf(angle + 180.0, -180.0, 180.0)
	return {"ahead": rel.dot(fwd), "side": rel.dot(right), "angle": angle, "off": Vector2(rel.dot(fwd), rel.dot(right)).length()}


static func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.001 else Vector3.FORWARD


## Whether all of a body of some size is inside a place of some size.
static func inside(c: Dictionary, body: Vector2, room: Vector2, slack: float = 0.12) -> bool:
	var a := deg_to_rad(absf(float(c["angle"])))
	var wide := (body.x * cos(a) + body.y * sin(a)) * 0.5
	var long := (body.y * cos(a) + body.x * sin(a)) * 0.5
	return absf(float(c["side"])) + wide <= room.x * 0.5 + slack and absf(float(c["ahead"])) + long <= room.y * 0.5 + slack


## How exactly it stands, 0 to 100. loose: metres off that cost everything.
static func accuracy(c: Dictionary, loose: float = 1.1) -> float:
	var by_place := clampf(1.0 - maxf(absf(float(c["side"])) - 0.08, 0.0) / (loose * 0.55), 0.0, 1.0) * 0.45 + clampf(1.0 - maxf(absf(float(c["ahead"])) - 0.12, 0.0) / loose, 0.0, 1.0) * 0.2
	var by_angle := clampf(1.0 - maxf(absf(float(c["angle"])) - 0.6, 0.0) / 9.0, 0.0, 1.0) * 0.35
	return (by_place + by_angle) * 100.0


## Points for a parking challenge: how exactly, how quickly, and whether anything was touched. helped: camera and guides on.
static func points(exact: float, seconds: float, par: float, touches: int, helped: bool) -> float:
	var quick := clampf(1.0 - (seconds - par) / (par * 2.0), 0.0, 1.0)
	return clampf(exact * 0.75 + quick * 25.0 - touches * 18.0, 0.0, 100.0) * (0.92 if helped else 1.0)


static func medal(score: float) -> int:
	return 3 if score >= 88.0 else (2 if score >= 74.0 else (1 if score >= 55.0 else 0))


const MEDALS := ["No medal", "Bronze", "Silver", "Gold"]
