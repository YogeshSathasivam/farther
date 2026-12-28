class_name TurnPlans
extends RefCounted
## The ways through junctions that somebody is about to need: worked out on other threads, kept, and shared by all
## vehicles of a size. See TurnWay.

const KEEP := 160

var gen: WorldGen
var _plans := {} # what was asked -> Plan


class Plan:
	extends RefCounted
	var way: TurnWay
	var question: Dictionary
	var body: Dictionary
	var gen: WorldGen
	var done := false
	var used := 0
	var _task := -1
	var _left := 0.3

	func begin() -> void:
		_task = WorkerThreadPool.add_task(_work, false, "way through a junction")

	func _work() -> void:
		way = TurnWay.make(gen, question, body)

	func finish() -> void:
		if not done:
			WorkerThreadPool.wait_for_task_completion(_task)
			done = true

	## Always taken up after the same time, however busy the machine is, so that a drive can be repeated exactly.
	func tick(dt: float) -> void:
		if not done:
			_left -= dt
			if _left <= 0.0:
				finish()


func _init(g: WorldGen) -> void:
	gen = g


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for p: Plan in _plans.values():
			p.finish()


func tick(dt: float) -> void:
	for p: Plan in _plans.values():
		p.tick(dt)


## The way for a question from TurnWay.ask, for a vehicle of a size; id tells sizes apart. Null while it is still
## being worked out, unless it is wanted at once, and null if there is none.
func find(question: Dictionary, body: Dictionary, id: Variant, at_once: bool) -> TurnWay:
	var key := [id, question["from"], question["from_forward"], question["to"], question["to_forward"], question["lane_in"], question["lane_out"], question["side"]]
	var p: Plan = _plans.get(key)
	if p == null:
		if _plans.size() >= KEEP:
			_tidy()
		p = Plan.new()
		p.gen = gen
		p.question = question
		p.body = body
		_plans[key] = p
		p.begin()
	p.used = Engine.get_physics_frames()
	if at_once:
		p.finish()
	return p.way if p.done else null


## Lets go of the half that has been unused for longest.
func _tidy() -> void:
	var ages: Array = _plans.values().map(func(p: Plan) -> int: return p.used)
	ages.sort()
	var limit: int = ages[ages.size() / 2]
	for key: Array in _plans.keys():
		var p: Plan = _plans[key]
		if p.done and p.used <= limit:
			_plans.erase(key)
