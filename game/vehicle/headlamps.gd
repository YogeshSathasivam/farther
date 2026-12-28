class_name Headlamps
extends RefCounted
## How headlamps light the road, for the player's vehicle and for traffic. A dipped beam is cut off just below the
## horizon, so it lights the road and people's legs but not their faces; a full beam is a narrow lamp of its own that
## reaches far ahead. Both are weak by day: the eye, like the picture here, is then set for far more light.
##
## Godot places a lamp's picture with the help of its shadow. A lamp without one takes the place of whichever lamp
## had its slot last, so the picture of the beam only ever goes on a lamp with a shadow. The others are a plain cone
## that points so far down that its upper edge lies on the horizon, which is cut off as well and costs nothing.

const COLOR := Color(1.0, 0.965, 0.91)
const ANGLE := 44.0
const DIPPED_RANGE := 78.0
const FULL_RANGE := 220.0
const DIPPED := 1.75 ## both lamps together
const FULL := 3.5
const CONE := 58.0 ## half the angle of a dipped beam without a picture
const CONE_UP := 0.4 ## its edge fades out a little, so it may end this far above the horizon
const DIPPED_BEAM: Texture2D = preload("res://assets/vehicles/beam_dipped.png") # painted by tools/art/build_beams.py

const SHEETING := preload("res://game/shaders/shine_back.gdshader")

static var _sheets := {} # colour and shine -> ShaderMaterial
static var strength := 1.0 ## 1 in the dark, a few hundredths at noon; the drive keeps it up to date


## Called every frame with how light it is outside (1 by day), how deep in a tunnel, and how much snow lies.
static func adapt(daylight: float, enclosed: float, snow_cover: float) -> void:
	var dark := clampf(maxf(1.0 - daylight, enclosed), 0.0, 1.0)
	# Snow throws back many times what asphalt does.
	strength = snappedf(lerpf(0.03, 1.0, dark * dark) * (1.0 - 0.6 * snow_cover), 0.005)


## Makes a lamp a dipped beam. `share` is its part of what the vehicle's lamps give together. With `casters` false
## nothing throws a shadow in it, but it still has the picture, for hardly more than a plain cone costs.
static func dip(l: SpotLight3D, share: float, shadow: bool, casters: bool = true) -> void:
	l.shadow_enabled = shadow
	l.shadow_caster_mask = 0xFFFFFFFF if casters else 0
	l.light_projector = DIPPED_BEAM if shadow else null
	l.spot_angle = ANGLE if shadow else CONE
	l.spot_angle_attenuation = 0.2 if shadow else 0.14
	l.rotation_degrees.x = 0.0 if shadow else CONE_UP - CONE
	l.spot_range = DIPPED_RANGE
	# Light on the road falls ever flatter with distance. Real lamps send more the nearer a ray is to the horizon;
	# a beam that grows with distance does the same without turning whatever stands close by white.
	l.spot_attenuation = -0.6
	l.light_volumetric_fog_energy = 0.03 if shadow else 0.1 # the fog knows nothing of the picture, which holds most of the light back
	_finish(l, DIPPED * share)


## Makes a lamp the narrow beam that full headlights add to the dipped ones.
static func reach(l: SpotLight3D, shadow: bool) -> void:
	l.shadow_enabled = shadow
	l.spot_angle = 14.0
	l.spot_angle_attenuation = 1.2
	l.spot_range = FULL_RANGE
	l.spot_attenuation = 0.35
	l.light_volumetric_fog_energy = 0.2
	_finish(l, FULL)


static func _finish(l: SpotLight3D, energy: float) -> void:
	l.light_color = COLOR
	l.light_specular = 0.5
	l.set_meta("full_energy", energy)
	refresh(l)


## Tells reflective sheeting where the player's lamps are. A strength of 0 means that they are off.
static func shine_from(lamp: Transform3D, lit: float, full: bool) -> void:
	var to := -lamp.basis.z.normalized()
	RenderingServer.global_shader_parameter_set("headlamp_at", Vector4(lamp.origin.x, lamp.origin.y, lamp.origin.z, lit))
	RenderingServer.global_shader_parameter_set("headlamp_to", Vector4(to.x, to.y, to.z, 1.0 if full else 0.0))


## Paint for road signs, cones and marker posts, which shines back at the player's headlamps.
static func sheeting(colour: Color, shine: float = 1.0) -> ShaderMaterial:
	var key := [colour, shine]
	if not _sheets.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHEETING
		m.set_shader_parameter("colour", colour)
		m.set_shader_parameter("shine", shine)
		_sheets[key] = m
	return _sheets[key]


## Follows the light outside.
static func refresh(l: SpotLight3D) -> void:
	var e: float = float(l.get_meta("full_energy", 0.0)) * strength
	if l.light_energy != e:
		l.light_energy = e
