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
## Pose used for the far-distance images (arms reaching), and by zombies
## grabbing at the player.
@export var strFarPoseAnimation := &"reach"
## Clawing at the player once it has hold of them. Only the 3D zombies
## play it; nothing bakes it into sprites.
@export var strAttackAnimation := &"attack"
## Hit reactions (see set_reaction).
@export var strStaggerAnimation := &"stagger"
@export var strFallenAnimation := &"fallen"

## What set_reaction shows.
const REACT_WALK := 0
const REACT_REACH := 1
const REACT_STAGGER := 2
const REACT_FALLEN := 3
const REACT_ATTACK := 4

var resVariant: ZombieVariant
var _resMaterial: Material

@onready var nodModel: Node3D = $Model
@onready var nodSkeleton: Skeleton3D = %GeneralSkeleton
@onready var nodBody: MeshInstance3D = %GeneralSkeleton/Body
@onready var nodAnim: AnimationPlayer = $AnimationPlayer

var _dicLengths := {}
var _fltBodyScale := 1.0
var _fltFall := -1.0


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
		_refresh_scale()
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


## Size variation is applied to the model only; physics bodies shouldn't be
## scaled. The model's own size (ZombieVariant.fltModelScale) comes on top.
func set_body_scale(fltScale: float) -> void:
	_fltBodyScale = fltScale
	_fltFall = -1.0
	set_fall(0.0)


## The drawn size: the horde's scale times the model's own.
func drawn_scale() -> float:
	return _fltBodyScale * (resVariant.fltModelScale if resVariant else 1.0)


func _refresh_scale() -> void:
	var fltFall := maxf(_fltFall, 0.0)
	_fltFall = -1.0
	set_fall(fltFall)


## Tip the whole model over backwards about the feet: 0 standing, 1 lying
## flat on its back. Used for knockdowns, deaths and getting back up.
func set_fall(fltFall: float) -> void:
	if fltFall == _fltFall:
		return
	_fltFall = fltFall
	# the zombie faces -Z, so falling backwards tips +Y toward +Z: +X rotation
	var trnBasis := Basis(Vector3.RIGHT, fltFall * PI * 0.5) * Basis(Vector3.UP, PI).scaled(Vector3.ONE * drawn_scale())
	# lift a little as it lands so the back rests on the ground, not under it
	nodModel.transform = Transform3D(trnBasis, Vector3(0.0, 0.12 * fltFall, 0.0))


## Show a hit reaction or attack instead of the walk cycle.
##   REACT_WALK     fltT = walk phase 0..1
##   REACT_REACH    fltT = 0..1 through the grab loop
##   REACT_ATTACK   fltT = 0..1 through the swipe loop (left, then right)
##   REACT_STAGGER  fltT = 0..1 through the knock-back
##   REACT_FALLEN   fltT = 0..1 through the lying loop; fltFall from set_fall
func set_reaction(intReaction: int, fltT: float, fltFall: float) -> void:
	set_fall(fltFall)
	match intReaction:
		REACT_REACH:
			pose(strFarPoseAnimation, fltT)
		REACT_ATTACK:
			if nodAnim.has_animation(strAttackAnimation):
				pose(strAttackAnimation, fltT)
			else:
				pose(strFarPoseAnimation, fltT)
		REACT_STAGGER:
			pose(strStaggerAnimation, fltT)
		REACT_FALLEN:
			pose(strFallenAnimation, fltT)
		_:
			pose(strWalkAnimation, fltT)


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
