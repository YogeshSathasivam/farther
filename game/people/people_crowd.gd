class_name PeopleCrowd
extends RefCounted
## Loads the people's shapes and colours and gives them to the native crowd, which poses and draws them.
## The numbers of movements and gestures here follow the lists in native/src/people/people_rig.h.

enum Clip {
	WALK_SLOW, WALK, WALK_FAST, WALK_F, WALK_F_FAST, WALK_OLD, WALK_CHILD, JOG, RUN,
	STAND, STAND_F, STAND_OLD, SHIFT, LOOK,
	SIT, SIT_CAR, SIT_BUS, STARTLE, JUMP, CROUCH, STEP_LEFT, STEP_RIGHT,
}
enum Over {
	NONE, PHONE_EAR, PHONE_READ, UMBRELLA, BAG, STICK, PRAM, POCKETS, CROSSED, TALK, TALK_B, LISTEN,
	WAVE, HAIL, POLE, LAP, HANDS_UP, POINT, HAND_HELD, CLASP, LEAD,
}

## Things carried, in the order of tools/art/people/props.py: a person's set is the sum of 1 << each.
enum Prop { UMBRELLA, STICK, HANDBAG, SHOPPING, BRIEFCASE, BACKPACK, PHONE, PRAM }

const HAND_LEFT := 12 # the bone, for get_joint
const PROP_REACH: Array[float] = [260.0, 60.0, 70.0, 90.0, 80.0, 120.0, 25.0, 200.0] # metres to which each is drawn
const FOLDER := "res://assets/people/"
const TOPS: Array[Color] = [
	Color("e9e7e1"), Color("d8d4c8"), Color("23262c"), Color("3a4252"), Color("6d7f96"), Color("8c3a35"), Color("4c6350"),
	Color("b9a78a"), Color("7a7f85"), Color("c8a24c"), Color("a7b9c9"), Color("5b3f4d"), Color("2f4a6b"), Color("c98d84"),
]
const BOTTOMS: Array[Color] = [
	Color("2b3448"), Color("3c4a63"), Color("55677f"), Color("1f2126"), Color("4a4a4c"), Color("8d7f66"), Color("5a5142"), Color("39402f"),
]
const OUTERS: Array[Color] = [
	Color("1f2227"), Color("2a3242"), Color("4b4f55"), Color("7d6a4d"), Color("3b4a3a"), Color("6b2f2b"), Color("8a8f94"), Color("a68f6a"), Color("27424f"),
]
const SHOES: Array[Color] = [Color("1a1919"), Color("33261d"), Color("5c4330"), Color("77736d"), Color("4a4d52")]
const ACCENTS: Array[Color] = [Color("7c2b2f"), Color("2d4668"), Color("6d6a63"), Color("3f5a48"), Color("20242b"), Color("a65f38")]
const HAIRS: Array[Color] = [Color("14110f"), Color("1d1714"), Color("2a201a"), Color("3a2c22"), Color("4d3b2c"), Color("6a5239"), Color("9a7f58"), Color("5c3a28")]
const HIVIS: Array[Color] = [Color("c8e01e"), Color("ff6a13")]
const GREYS: Array[Color] = [Color("8d8b88"), Color("b9b6b1"), Color("d8d6d2")]
const IRISES: Array[Color] = [Color("3a2314"), Color("4b2f1a"), Color("5d4a2c"), Color("56694f"), Color("5f7f96"), Color("6d7680")]

var sim: PeopleSim
var cast: PeopleCast
var near_mat := ShaderMaterial.new()
var far_mat := ShaderMaterial.new()
var _keep: Array[Resource] = [] # shapes the crowd draws: freed with it


func _init(scenario: RID, layers: int = 1) -> void:
	cast = load(FOLDER + "cast.res") as PeopleCast
	sim = PeopleSim.new()
	sim.set_scenario(scenario, layers)
	near_mat.shader = load("res://game/shaders/person.gdshader") as Shader
	far_mat.shader = load("res://game/shaders/person_far.gdshader") as Shader
	for m: ShaderMaterial in [near_mat, far_mat]:
		for pair: Array in [["cloth_tex", "cloth_albedo.webp"], ["surface_tex", "cloth_surface.webp"], ["hair_tex", "hair.webp"], ["skin_tex", "skin.webp"]]:
			m.set_shader_parameter(pair[0], load(FOLDER + pair[1]))
		RenderingServer.material_set_param(m.get_rid(), "pose_tex", sim.get_pose_texture())
		RenderingServer.material_set_param(m.get_rid(), "look_tex", sim.get_look_texture())
	for i in cast.names.size():
		var id := sim.add_model(cast.joints.slice(i * 96, i * 96 + 96), cast.fix.slice(i * 288, i * 288 + 288), cast.tall[i])
		for level in 2:
			var mesh := load("%sshapes/%s_%d.res" % [FOLDER, cast.names[i], level]) as ArrayMesh
			mesh.surface_set_material(0, near_mat)
			_keep.append(mesh)
			sim.set_model_mesh(id, level, mesh.get_rid())
	for i in cast.props.size():
		var mesh := load("%sshapes/prop_%s.res" % [FOLDER, cast.props[i]]) as ArrayMesh
		mesh.surface_set_material(0, near_mat)
		_keep.append(mesh)
		sim.set_prop_mesh(i, mesh.get_rid(), PROP_REACH[i])
	for i in 2:
		var sheet := load("%sfar_%d.res" % [FOLDER, i]) as Texture2D
		var mat := far_mat if i == 0 else far_mat.duplicate() as ShaderMaterial
		if i == 1: # a copy does not carry what was set past the material itself
			RenderingServer.material_set_param(mat.get_rid(), "pose_tex", sim.get_pose_texture())
			RenderingServer.material_set_param(mat.get_rid(), "look_tex", sim.get_look_texture())
		mat.set_shader_parameter("far_tex", sheet)
		var points := PackedVector3Array()
		points.resize(cast.far_points[i])
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = points
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(0, mat)
		_keep.append(mesh)
		_keep.append(mat)
		sim.set_far_mesh(i, mesh.get_rid())


func model(name: String) -> int:
	return cast.names.find(name)


## Eight colours for one person, picked by chance to suit their age.
func colours(who: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var tone := rng.randf_range(0.86, 1.1)
	out.append_array([tone, tone * rng.randf_range(0.97, 1.01), tone * rng.randf_range(0.94, 1.01), -1.0])
	var age := cast.age[who]
	var fair := cast.fair[who] > 0.9
	var hair: Array[Color] = HAIRS if fair else HAIRS.slice(0, 3)
	if rng.randf() < clampf((age - 42.0) / 24.0, 0.0, 1.0):
		hair = GREYS
	var outer := HIVIS if (cast.tags[who].has("worker") or cast.tags[who].has("worker_cold")) else OUTERS
	for list: Array[Color] in [TOPS, BOTTOMS, SHOES, outer, ACCENTS, hair, IRISES if fair else IRISES.slice(0, 2)]:
		var c := list[rng.randi() % list.size()].srgb_to_linear()
		var k := rng.randf_range(0.88, 1.12)
		out.append_array([c.r * k, c.g * k, c.b * k, 0.0])
	return out
