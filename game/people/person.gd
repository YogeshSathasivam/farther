class_name Person
extends RefCounted
## One person. Most look after themselves; People.spawn_waiting gives one to a job, which then says what to do.

signal arrived ## at the end of walk_to
signal boarded ## in their seat
signal left_behind ## the vehicle drove off while they were still outside; they go back to where they were and say "arrived" there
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
var phone := 0 # what they do with it: read or talk, 0 without one
var phone_away := 0.0 # when it went into the pocket, 0 in the hand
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
var due := 0.0 # by when whoever belongs to a job should have done what they are at; after that they simply are there
var pushes := false # walks on through whoever is in the way
var skips := false # fades away to be there
var again := false # sat down again, as it drove on while they were getting out
var home := PackedFloat64Array() # where they were told to board
var door_was := Vector3.ZERO # where the door was then, in the world's axes without its origin
var driving := 0.0 # seconds that it has been driving off
var past := false # gets by a door that does not open
var vehicle: Node3D
var door: Dictionary = {}
var seat := Vector3.ZERO
var after := PackedFloat64Array() # the way from the vehicle, and the same in its own axes, if it moves on before they are out
var after_here := PackedVector3Array()
var people: Node


func alive() -> bool:
	return id >= 0


## Where they stand, in the world: x, y, z, and the way they face.
func place() -> PackedFloat64Array:
	return people.crowd.sim.get_place(id) if alive() else PackedFloat64Array([0.0, 0.0, 0.0, 0.0])


## Walks along points (Vector3 in the scene, or world x, y, z in a PackedFloat64Array), then says "arrived".
func walk_to(line: Variant, speed: float = 0.0) -> void:
	people.walk(self, line, speed)


## Gets into a vehicle by one of its doors: goes there, opens it, climbs in and sits. Says "boarded" at the end, or
## "left_behind" when the vehicle drives off before they are inside.
func board(v: Node3D, which: Variant = null) -> void:
	people.board(self, v, which)


## Gets out by a door and walks off along the points. Says "left" at the end. While the vehicle moves they stay seated.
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
	skips = false
	if not alive():
		return
	people.crowd.sim.set_kept(id, false)
	people.crowd.sim.set_pushing(id, false)
	if busy == "leave" or busy == "off" and vehicle == null: # they finish that by themselves
		return
	if busy == "board" or busy == "ride":
		fading = -1.0 # nobody asks for them any more
		return
	if vehicle != null:
		people._door_open(self, false)
		vehicle = null
	busy = ""
