class_name PeopleCast
extends Resource
## Everyone the streets can be filled with: their names, sizes and skeletons. Written by tools/art/people/pack.gd.

@export var names := PackedStringArray()
@export var tall := PackedFloat32Array()
@export var gender := PackedFloat32Array()
@export var age := PackedFloat32Array()
@export var fair := PackedFloat32Array() # above 0.9: hair may be light
@export var tags: Array[PackedStringArray] = []
@export var joints := PackedFloat32Array()
@export var fix := PackedFloat32Array()
@export var far_points := PackedInt32Array()
@export var props := PackedStringArray()
