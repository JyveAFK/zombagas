class_name PlayerPose
extends RefCounted
## Procedural poses for the player on the shared Synty-style rig, applied
## to the skeleton every frame (no AnimationPlayer). Placeholder until the
## player has real animations; the bat combat only needs the timings in
## player.gd, so swapping these for authored clips later changes nothing there.
##
## A pose is two small sets of numbers, which blend by plain interpolation:
##   upper body (UPPER_KEYS): how far the chest twists and bends, where each
##     arm points relative to the chest, elbow bends, and where the bat points
##   legs: run cycle phase and amount, crouch and stance (from the upper pose)
## Model space here is the model's own: it faces +Z, its left is +X, Y is up
## (see tools/zombie_animations.gd for the rotation signs).
## Angles in the upper pose, all radians:
##   twist  chest turned left (+) or right (-), spread over the three spine bones
##   bend   chest leaning forward (+)
##   lean   chest tilted to its right (+)
##   arm_r_yaw / arm_l_yaw  arm direction around the chest: 0 = straight out
##          to that side (the T-pose), PI/2 = pointing forward, more = across
##          the body
##   arm_r_drop / arm_l_drop  arm lowered (+) or raised (-) from horizontal
##   elbow_r / elbow_l  forearm bent forward
##   bat_yaw   bat direction around the chest: 0 forward, + to the left
##   bat_pitch bat raised (+) or lowered (-) from horizontal
##   crouch    metres the hips drop
##   stance    0 feet together .. 1 wide, right foot back (swing stance)

const UPPER_KEYS: Array[StringName] = [
	&"twist", &"bend", &"lean",
	&"arm_r_yaw", &"arm_r_drop", &"elbow_r",
	&"arm_l_yaw", &"arm_l_drop", &"elbow_l",
	&"bat_yaw", &"bat_pitch", &"crouch", &"stance",
]

## Ready stance, bat resting up on the right shoulder.
const CARRY := {
	"twist": -0.15, "bend": 0.08, "lean": 0.0,
	"arm_r_yaw": 1.0, "arm_r_drop": 1.05, "elbow_r": 2.0,
	"arm_l_yaw": 0.55, "arm_l_drop": 1.3, "elbow_l": 0.35,
	"bat_yaw": -0.45, "bat_pitch": 2.05, "crouch": 0.0, "stance": 0.15,
}
## Light swing, forehand (right to left) and its mirror, the backhand.
const LIGHT_WINDUP := {
	"twist": -0.75, "bend": 0.1, "lean": 0.05,
	"arm_r_yaw": 0.35, "arm_r_drop": 0.35, "elbow_r": 1.5,
	"arm_l_yaw": 1.2, "arm_l_drop": 0.9, "elbow_l": 1.2,
	"bat_yaw": -1.75, "bat_pitch": 0.55, "crouch": 0.03, "stance": 0.6,
}
const LIGHT_CONTACT := {
	"twist": 0.2, "bend": 0.18, "lean": 0.0,
	"arm_r_yaw": 1.45, "arm_r_drop": 0.4, "elbow_r": 0.25,
	"arm_l_yaw": 1.0, "arm_l_drop": 1.0, "elbow_l": 0.8,
	"bat_yaw": 0.05, "bat_pitch": 0.1, "crouch": 0.04, "stance": 0.6,
}
const LIGHT_FOLLOW := {
	"twist": 0.8, "bend": 0.15, "lean": -0.05,
	"arm_r_yaw": 2.35, "arm_r_drop": 0.45, "elbow_r": 0.7,
	"arm_l_yaw": 0.3, "arm_l_drop": 1.1, "elbow_l": 0.6,
	"bat_yaw": 1.5, "bat_pitch": 0.45, "crouch": 0.03, "stance": 0.6,
}
const BACK_CONTACT := {
	"twist": -0.25, "bend": 0.18, "lean": 0.0,
	"arm_r_yaw": 1.2, "arm_r_drop": 0.45, "elbow_r": 0.3,
	"arm_l_yaw": 1.3, "arm_l_drop": 1.0, "elbow_l": 0.8,
	"bat_yaw": -0.15, "bat_pitch": 0.1, "crouch": 0.04, "stance": 0.6,
}
## Charged swing: wound right back with the bat high, then a big
## diagonal chop down across the body.
const HEAVY_WINDUP := {
	"twist": -1.15, "bend": -0.05, "lean": 0.12,
	"arm_r_yaw": 0.15, "arm_r_drop": -0.45, "elbow_r": 1.7,
	"arm_l_yaw": 1.45, "arm_l_drop": 0.2, "elbow_l": 1.5,
	"bat_yaw": -2.3, "bat_pitch": 1.2, "crouch": 0.1, "stance": 1.0,
}
const HEAVY_CONTACT := {
	"twist": 0.3, "bend": 0.38, "lean": -0.05,
	"arm_r_yaw": 1.5, "arm_r_drop": 0.55, "elbow_r": 0.1,
	"arm_l_yaw": 1.1, "arm_l_drop": 0.75, "elbow_l": 0.3,
	"bat_yaw": 0.2, "bat_pitch": -0.3, "crouch": 0.12, "stance": 1.0,
}
const HEAVY_FOLLOW := {
	"twist": 1.15, "bend": 0.42, "lean": -0.12,
	"arm_r_yaw": 2.6, "arm_r_drop": 0.85, "elbow_r": 0.45,
	"arm_l_yaw": 0.4, "arm_l_drop": 1.15, "elbow_l": 0.5,
	"bat_yaw": 1.55, "bat_pitch": -0.4, "crouch": 0.08, "stance": 1.0,
}
## Shoulder barge: turned side-on, right shoulder leading, bat tucked in.
const BARGE := {
	"twist": 1.25, "bend": 0.35, "lean": 0.1,
	"arm_r_yaw": 1.25, "arm_r_drop": 1.15, "elbow_r": 2.1,
	"arm_l_yaw": 1.5, "arm_l_drop": 1.1, "elbow_l": 1.9,
	"bat_yaw": 0.35, "bat_pitch": 1.15, "crouch": 0.09, "stance": 0.8,
}

var nodSkeleton: Skeleton3D
## Pose output, model space, ready for the bat (player.gd places it).
var vc3BatDir := Vector3.UP
var _dicBoneIndex := {}  # lower-case bone name -> index
var _intOrderArray := PackedInt32Array()
var _trnRestGlobalArray: Array[Basis] = []
var _trnRestLocalArray: Array[Basis] = []
var _trnPosedArray: Array[Basis] = []
var _intPelvis := -1
var _vc3PelvisRest := Vector3.ZERO


func _init(nodSkeletonIn: Skeleton3D) -> void:
	nodSkeleton = nodSkeletonIn
	var intBoneCount := nodSkeleton.get_bone_count()
	for intBone in intBoneCount:
		_dicBoneIndex[nodSkeleton.get_bone_name(intBone).to_lower()] = intBone
	_intOrderArray = _parents_first()
	_trnRestGlobalArray.resize(intBoneCount)
	_trnRestLocalArray.resize(intBoneCount)
	_trnPosedArray.resize(intBoneCount)
	for intBone in _intOrderArray:
		var intParent := nodSkeleton.get_bone_parent(intBone)
		_trnRestLocalArray[intBone] = nodSkeleton.get_bone_rest(intBone).basis
		_trnRestGlobalArray[intBone] = _trnRestLocalArray[intBone] if intParent == -1 else _trnRestGlobalArray[intParent] * _trnRestLocalArray[intBone]
	_intPelvis = bone("pelvis")
	if _intPelvis != -1:
		_vc3PelvisRest = nodSkeleton.get_bone_rest(_intPelvis).origin


## Bone index by name, ignoring case (-1 if the rig has no such bone).
func bone(strName: String) -> int:
	return _dicBoneIndex.get(strName.to_lower(), -1)


## Blend two upper-body poses: fltT 0 = dicA, 1 = dicB.
static func blend(dicA: Dictionary, dicB: Dictionary, fltT: float) -> Dictionary:
	var dicOut := {}
	for strKey in UPPER_KEYS:
		dicOut[strKey] = lerpf(dicA.get(strKey, 0.0), dicB.get(strKey, 0.0), fltT)
	return dicOut


## Pose the skeleton.
##   dicUpper     upper-body pose (see the keys above)
##   fltRunPhase  0..1 through a stride
##   fltRun       0 standing .. 1 full run
##   fltArmSwing  0..1: how much the left arm swings with the stride (only
##                when it isn't busy with the bat)
func apply(dicUpper: Dictionary, fltRunPhase: float, fltRun: float, fltArmSwing: float) -> void:
	var fltSin := sin(fltRunPhase * TAU)
	var fltCos := cos(fltRunPhase * TAU)
	var fltTwist: float = dicUpper.twist
	var fltBend: float = dicUpper.bend + 0.12 * fltRun
	var fltLean: float = dicUpper.lean
	var fltStance: float = dicUpper.stance * (1.0 - fltRun)  # running wins over the swing stance
	var dicDelta := {}

	# legs: stride when running, braced stance when swinging
	var fltStride := 0.55 * fltRun
	var trnPelvis := _rot(0.0, fltSin * 0.15 * fltRun - fltTwist * 0.2, 0.0)
	_put_delta(dicDelta, "pelvis", trnPelvis)
	_put_delta(dicDelta, "thigh_l", _rot(-fltStride * fltSin - 0.25 * fltStance - 0.08 * fltRun, 0.0, 0.1 * fltStance))
	_put_delta(dicDelta, "thigh_r", _rot(fltStride * fltSin + 0.3 * fltStance - 0.08 * fltRun, 0.0, -0.1 * fltStance))
	_put_delta(dicDelta, "calf_l", _rot(0.08 + 0.7 * fltRun * maxf(0.0, fltSin) + 0.15 * fltStance, 0.0, 0.0))
	_put_delta(dicDelta, "calf_r", _rot(0.08 + 0.7 * fltRun * maxf(0.0, -fltSin) + 0.25 * fltStance, 0.0, 0.0))

	# chest: twist, bend and lean spread over the spine, relative to the hips
	var trnSpine := _rot(fltBend * 0.35, fltTwist * 0.3, -fltLean * 0.33)
	_put_delta(dicDelta, "spine_01", trnSpine)
	_put_delta(dicDelta, "spine_02", trnSpine)
	_put_delta(dicDelta, "spine_03", trnSpine)
	var trnChest := trnSpine * trnSpine * trnSpine * trnPelvis
	# head keeps looking where we're going
	_put_delta(dicDelta, "neck_01", _rot(-fltBend * 0.3, -fltTwist * 0.35, fltLean * 0.3))
	_put_delta(dicDelta, "head", _rot(-fltBend * 0.3, -fltTwist * 0.35, fltLean * 0.3))

	# arms, in the chest's frame
	var fltSwing := fltArmSwing * fltRun * fltSin * 0.6
	var trnArmR := Basis(Vector3.UP, dicUpper.arm_r_yaw) * Basis(Vector3.BACK, dicUpper.arm_r_drop)
	var trnArmL := Basis(Vector3.UP, -dicUpper.arm_l_yaw - fltSwing) * Basis(Vector3.BACK, -dicUpper.arm_l_drop)
	var trnUpperR := trnChest * trnArmR
	var trnUpperL := trnChest * trnArmL
	_put_delta(dicDelta, "upperarm_r", trnUpperR * trnChest.inverse())
	_put_delta(dicDelta, "upperarm_l", trnUpperL * trnChest.inverse())
	_put_delta(dicDelta, "lowerarm_r", trnUpperR * Basis(Vector3.UP, dicUpper.elbow_r) * trnUpperR.inverse())
	_put_delta(dicDelta, "lowerarm_l", trnUpperL * Basis(Vector3.UP, -dicUpper.elbow_l - absf(fltSwing) * 0.5) * trnUpperL.inverse())

	vc3BatDir = trnChest * (Basis(Vector3.UP, dicUpper.bat_yaw) * Basis(Vector3.RIGHT, -dicUpper.bat_pitch) * Vector3.BACK)

	# P_b = D_b * P_parent * (R_parent^-1 * R_b), see ZombieAnimations
	for intBone in _intOrderArray:
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var trnDelta: Basis = dicDelta.get(intBone, Basis.IDENTITY)
		var trnPosed: Basis
		if intParent == -1:
			trnPosed = trnDelta * _trnRestGlobalArray[intBone]
		else:
			trnPosed = trnDelta * _trnPosedArray[intParent] * _trnRestLocalArray[intBone]
		_trnPosedArray[intBone] = trnPosed
		var trnLocal := trnPosed if intParent == -1 else _trnPosedArray[intParent].inverse() * trnPosed
		nodSkeleton.set_bone_pose_rotation(intBone, trnLocal.orthonormalized().get_rotation_quaternion())
	if _intPelvis != -1:
		var fltBob := absf(fltCos) * 0.05 * fltRun
		nodSkeleton.set_bone_pose_position(_intPelvis, _vc3PelvisRest - Vector3(0.0, dicUpper.crouch + fltBob + 0.03 * fltStance, 0.0))


func _put_delta(dicDelta: Dictionary, strBone: String, trnDelta: Basis) -> void:
	var intBone := bone(strBone)
	if intBone != -1:
		dicDelta[intBone] = trnDelta


static func _rot(fltX: float, fltY: float, fltZ: float) -> Basis:
	return Basis(Vector3.RIGHT, fltX) * Basis(Vector3.UP, fltY) * Basis(Vector3.BACK, fltZ)


func _parents_first() -> PackedInt32Array:
	var intOutArray := PackedInt32Array()
	var intPendingArray := []
	for intBone in nodSkeleton.get_bone_count():
		if nodSkeleton.get_bone_parent(intBone) == -1:
			intPendingArray.append(intBone)
	while not intPendingArray.is_empty():
		var intBone: int = intPendingArray.pop_front()
		intOutArray.append(intBone)
		for intChild in nodSkeleton.get_bone_children(intBone):
			intPendingArray.append(intChild)
	return intOutArray
