class_name Person
extends RefCounted
## One person. Most look after themselves; People.spawn_waiting gives one to a job, which then says what to do.

signal arrived ## at the end of walk_to
signal boarded ## in their seat
signal left ## out of the vehicle and at the end of the way given to leave

var id := -1 # in the native crowd; -1 once gone
var model := 0
var look_seed := 0
var style := 0 # way of walking: 0 man, 1 woman, 2 old, 3 child
var idle := 0
var pace := 1.35
var scale := 1.0
var lat := 0.0 # which part of the pavement they like
var carries := 0 # bits of PeopleCrowd.Prop
var job := false # belongs to a taxi or bus job: never taken away by itself
var with: Person # walks or talks with this one
var way := 0 # Walkways way the line ends on, and which way along it
var way_forward := true
var points := PackedFloat64Array()
var gates: Array = [] # crossings on the line: [metres from its start, way id]
var gate_wait := 0.0
var start := Vector3.ZERO # where they stood when the door opened, and where they are on the way in, in the vehicle's axes
var inside := Vector3.ZERO
var inside_yaw := 0.0
var on_crossing := 0 # the crossing they are on, until that far along the line
var crossing_end := 0.0
var busy := "" # what they are at when not walking: talk, stop, about, stroll, enter, exit, wait, walk, ride, board, leave
var until := 0.0
var spot: RefCounted # the stop or square they are at, see Gatherings
var door_next := 0.0 # when they may next think of going into a building
var fading := 0.0 # -1 going, 1 coming
var shown := 1.0
var roofed := false # waits in a shelter
var stage := 0 # steps of getting in and out
var vehicle: Node3D
var door: Dictionary = {}
var seat := Vector3.ZERO
var after := PackedFloat64Array()
var people: Node


func alive() -> bool:
	return id >= 0


## Where they stand, in the world: x, y, z, and the way they face.
func place() -> PackedFloat64Array:
	return people.crowd.sim.get_place(id) if alive() else PackedFloat64Array([0.0, 0.0, 0.0, 0.0])


## Walks along points (Vector3 in the scene, or world x, y, z in a PackedFloat64Array), then says "arrived".
func walk_to(line: Variant, speed: float = 0.0) -> void:
	people.walk(self, line, speed)


## Gets into a vehicle by one of its doors: goes there, opens it, climbs in and sits. Says "boarded" at the end.
func board(v: Node3D, which: Variant = null) -> void:
	people.board(self, v, which)


## Gets out by a door and walks off along the points. Says "left" at the end.
func leave(v: Node3D, which: Variant = null, line: Variant = null) -> void:
	people.leave(self, v, which, line)


func wave() -> void:
	if alive():
		people.crowd.sim.overlay(id, 0, PeopleCrowd.Over.HAIL if busy == "wait" else PeopleCrowd.Over.WAVE, 0.25)
		until = maxf(until, people.clock + 2.6)
		people.waving[id] = people.clock + 2.6


## Turns the head: degrees to the left of straight ahead, and up.
func look(yaw: float, pitch: float = 0.0) -> void:
	if alive():
		people.crowd.sim.look_at(id, yaw, pitch)


## Gives the person back to the street: they walk away on their own and are forgotten when out of sight.
func release() -> void:
	job = false
	busy = ""
