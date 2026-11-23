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

@export var strWalkAnimation := &"walk"
@export var strIdleAnimation := &"idle"
## Pose used for the far-distance images (arms reaching).
@export var strFarPoseAnimation := &"reach"

var resVariant: ZombieVariant
var _resMaterial: Material

@onready var nodModel: Node3D = $Model
@onready var nodSkeleton: Skeleton3D = %GeneralSkeleton
@onready var nodBody: MeshInstance3D = %GeneralSkeleton/Body
@onready var nodAnim: AnimationPlayer = $AnimationPlayer

var _dicLengths := {}


func _ready() -> void:
	set_physics_process(false)
	nodAnim.speed_scale = 0.0  # we seek by hand


## Show model `appearance` from the roster.
func set_appearance(resRoster: ZombieRoster, intAppearance: int) -> void:
	var resVariantIn := resRoster.variant_of(intAppearance)
	if resVariantIn != resVariant:
		resVariant = resVariantIn
		nodBody.mesh = resVariantIn.resMesh
		nodBody.skin = resVariantIn.resSkin
	var resMaterialIn := resRoster.material_of(intAppearance)
	if resMaterialIn != _resMaterial:
		_resMaterial = resMaterialIn
		nodBody.material_override = resMaterialIn


## Random 0..1 that picks this zombie's clothing colours, see
## zombie_tint.gdshaderinc.
func set_tint_seed(fltSeed: float) -> void:
	nodBody.set_instance_shader_parameter("tint_seed", fltSeed)


## How much of the body shows, 0..1, while it cross-fades with its
## billboard (see shaders/zombie_dither.gdshaderinc). 1 = solid.
func set_fade(fltFade: float) -> void:
	nodBody.set_instance_shader_parameter("fade", fltFade)


## Size variation is applied to the model only; physics bodies shouldn't be scaled.
func set_body_scale(fltScale: float) -> void:
	nodModel.scale = Vector3(fltScale, fltScale, fltScale)


## Pose the walk cycle. phase is 0..1 over one full stride.
func set_walk_phase(fltPhase: float) -> void:
	pose(strWalkAnimation, fltPhase)


## Show `anim_name` at `t01` (0..1) of its length.
func pose(strAnimName: StringName, fltT01: float) -> void:
	if not nodAnim.has_animation(strAnimName):
		return
	if nodAnim.assigned_animation != String(strAnimName):
		nodAnim.play(strAnimName)
		nodAnim.speed_scale = 0.0
	nodAnim.seek(fltT01 * _length(strAnimName), true)


func set_debug_overlay(resMaterial: Material) -> void:
	nodBody.material_overlay = resMaterial


func _length(strAnimName: StringName) -> float:
	if not _dicLengths.has(strAnimName):
		_dicLengths[strAnimName] = nodAnim.get_animation(strAnimName).length
	return _dicLengths[strAnimName]
