class_name Zombie
extends CharacterBody3D
## Base zombie scene (zombies/zombie.tscn), used for the full 3D near tier.
##
##   Zombie (CharacterBody3D, collision layer 2 so hits can find it later)
##     CollisionShape3D (capsule)
##     Model (turned to face -Z; imported humanoids face +Z)
##       GeneralSkeleton (Skeleton3D, unique name, Godot humanoid bone names)
##         Body (MeshInstance3D, mesh swapped per variant)
##     AnimationPlayer (shared AnimationLibrary)
##
## The horde moves zombies itself and drives animation from each zombie's
## walk phase, so a 3D zombie strides in step with its sprite version.
## The skeleton is named GeneralSkeleton with a unique name because that is
## what Godot's humanoid retargeting produces, so animations exported from
## a retargeted import play here unchanged.

@export var walk_animation := &"walk"
@export var idle_animation := &"idle"
## Pose used for the far-distance images (arms reaching).
@export var far_pose_animation := &"reach"

var variant: ZombieVariant
var _material: Material

@onready var model: Node3D = $Model
@onready var skeleton: Skeleton3D = %GeneralSkeleton
@onready var body: MeshInstance3D = %GeneralSkeleton/Body
@onready var anim: AnimationPlayer = $AnimationPlayer

var _lengths := {}


func _ready() -> void:
	set_physics_process(false)
	anim.speed_scale = 0.0  # we seek by hand


## Show model `appearance` from the roster.
func set_appearance(roster: ZombieRoster, appearance: int) -> void:
	var v := roster.variant_of(appearance)
	if v != variant:
		variant = v
		body.mesh = v.mesh
		body.skin = v.skin
	var mat := roster.material_of(appearance)
	if mat != _material:
		_material = mat
		body.material_override = mat


## Random 0..1 that picks this zombie's clothing colours, see
## zombie_tint.gdshaderinc.
func set_tint_seed(t: float) -> void:
	body.set_instance_shader_parameter("tint_seed", t)


## Size variation is applied to the model only; physics bodies shouldn't be scaled.
func set_body_scale(s: float) -> void:
	model.scale = Vector3(s, s, s)


## Pose the walk cycle. phase is 0..1 over one full stride.
func set_walk_phase(phase: float) -> void:
	pose(walk_animation, phase)


## Show `anim_name` at `t01` (0..1) of its length.
func pose(anim_name: StringName, t01: float) -> void:
	if not anim.has_animation(anim_name):
		return
	if anim.assigned_animation != String(anim_name):
		anim.play(anim_name)
		anim.speed_scale = 0.0
	anim.seek(t01 * _length(anim_name), true)


func set_debug_overlay(mat: Material) -> void:
	body.material_overlay = mat


func _length(anim_name: StringName) -> float:
	if not _lengths.has(anim_name):
		_lengths[anim_name] = anim.get_animation(anim_name).length
	return _lengths[anim_name]
