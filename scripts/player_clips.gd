class_name PlayerClips
extends RefCounted
## Plays tagged animation clips (from the Animation Manager) on the player,
## layered over the code poses in PlayerPose:
##   - idle, walk and run blend by ground speed, walk and run in step with
##     each other and played faster or slower to match the speed (using each
##     clip's "move_speed" tag, so the feet don't slide)
##   - the clips drive the legs and hips always, the spine and head when not
##     fighting, and the left arm when it isn't busy; the right arm follows
##     only the idle clip (the bat goes with the hand), and keeps the code
##     carry pose for walk, run and fighting
##   - a tagged attack clip, when one is playing, drives the whole upper body
## Any clip type the player doesn't have falls back to the code pose, so with
## no clips at all nothing changes.

const GROUP_LEGS := 0
const GROUP_SPINE := 1
const GROUP_ARM_L := 2
const GROUP_ARM_R := 3

## One clip, ready to sample on this skeleton.
class Clip:
	var resAnimation: Animation
	var strName := ""
	var fltLength := 1.0
	var fltMoveSpeed := 0.0
	var fltHitTime := -1.0
	var intTrackArray := PackedInt32Array()  # rotation track per bone, -1 none
	var intHipsTrack := -1

	func rotation(intBone: int, fltTime: float) -> Quaternion:
		return resAnimation.rotation_track_interpolate(intTrackArray[intBone], fltTime)


var nodSkeleton: Skeleton3D
var objIdle: Clip
var objWalk: Clip
var objRun: Clip
var objAttack: Clip
## Fastest a walk or run clip is sped up to keep up with the player.
var fltRateMax := 1.6
var _intGroupArray := PackedInt32Array()
var _intHips := -1
var _fltIdleTime := 0.0
var _fltStepPhase := 0.0  # 0..1 through the walk/run cycle
var _fltWalkWeight := 0.0
var _fltRunWeight := 0.0
var _fltIdleWeight := 0.0
var _fltAttackTime := -1.0
var _fltAttackRate := 1.0
var _fltArmRWeight := 0.0  # how much the idle clip moved the right arm last apply()


## nodPlayer's clips by type, with any names given taking priority
## ("" = the first clip tagged with that type).
func _init(nodPlayer: AnimationPlayer, nodSkeletonIn: Skeleton3D, dicNames: Dictionary) -> void:
	nodSkeleton = nodSkeletonIn
	var objRig := HumanoidRig.new(nodSkeleton)
	_intHips = objRig.bone(&"Hips")
	_intGroupArray.resize(nodSkeleton.get_bone_count())
	for intBone in objRig.intOrderArray:
		_intGroupArray[intBone] = _group_of(objRig, intBone)
	objIdle = _find(nodPlayer, "idle", dicNames.get("idle", ""))
	objWalk = _find(nodPlayer, "walk", dicNames.get("walk", ""))
	objRun = _find(nodPlayer, "run", dicNames.get("run", ""))
	objAttack = _find(nodPlayer, "attack", dicNames.get("attack", ""))
	if objAttack and objAttack.fltHitTime < 0.0:
		objAttack = null  # an attack needs a hit time to time the bat against


func has_any() -> bool:
	return objIdle != null or objWalk != null or objRun != null or objAttack != null


func summary() -> String:
	var strPartArray := PackedStringArray()
	for objClip in [objIdle, objWalk, objRun, objAttack]:
		if objClip:
			strPartArray.append(objClip.strName)
	return ", ".join(strPartArray) if not strPartArray.is_empty() else "none"


## Start the attack clip (fltRate > 1 plays it faster). Returns its hit
## time and length in real seconds, or an empty dictionary if there is none.
func start_attack(fltRate := 1.0) -> Dictionary:
	if objAttack == null:
		return {}
	_fltAttackTime = 0.0
	_fltAttackRate = fltRate
	return {"hit": objAttack.fltHitTime / fltRate, "end": objAttack.fltLength / fltRate}


func stop_attack() -> void:
	_fltAttackTime = -1.0


func attacking() -> bool:
	return _fltAttackTime >= 0.0


## Move the clips on. fltSpeed is the player's ground speed in m/s.
func advance(fltDelta: float, fltSpeed: float) -> void:
	_fltIdleTime += fltDelta
	if _fltAttackTime >= 0.0:
		_fltAttackTime += fltDelta * _fltAttackRate
		if _fltAttackTime >= objAttack.fltLength:
			_fltAttackTime = -1.0
	# speed -> weights along idle (0) .. walk .. run
	var fltWalkSpeed := objWalk.fltMoveSpeed if objWalk else 0.0
	var fltRunSpeed := objRun.fltMoveSpeed if objRun else 0.0
	_fltIdleWeight = 0.0
	_fltWalkWeight = 0.0
	_fltRunWeight = 0.0
	var fltStepSpeed := 1.0
	var fltCycle := 1.0
	if objWalk and objRun:
		if fltSpeed <= fltWalkSpeed:
			_fltWalkWeight = clampf(fltSpeed / fltWalkSpeed, 0.0, 1.0)
		else:
			_fltRunWeight = clampf((fltSpeed - fltWalkSpeed) / maxf(fltRunSpeed - fltWalkSpeed, 0.01), 0.0, 1.0)
			_fltWalkWeight = 1.0 - _fltRunWeight
		var fltT := _fltRunWeight / maxf(_fltWalkWeight + _fltRunWeight, 0.0001)
		fltStepSpeed = lerpf(fltWalkSpeed, fltRunSpeed, fltT)
		fltCycle = lerpf(objWalk.fltLength, objRun.fltLength, fltT)
	elif objWalk or objRun:
		var objOnly: Clip = objWalk if objWalk else objRun
		var fltWeight := clampf(fltSpeed / objOnly.fltMoveSpeed, 0.0, 1.0)
		if objWalk:
			_fltWalkWeight = fltWeight
		else:
			_fltRunWeight = fltWeight
		fltStepSpeed = objOnly.fltMoveSpeed
		fltCycle = objOnly.fltLength
	_fltIdleWeight = 1.0 - _fltWalkWeight - _fltRunWeight if objIdle else 0.0
	var fltRate := clampf(fltSpeed / maxf(fltStepSpeed, 0.01), 0.5, fltRateMax)
	_fltStepPhase = fposmod(_fltStepPhase + fltDelta * fltRate / maxf(fltCycle, 0.01), 1.0)


## Layer the clips over the pose already on the skeleton. Weights per part
## of the body, 0 = keep the code pose, 1 = all clip. fltCrouch is the code
## pose's hip drop (metres), kept on top of the clip's hips. fltArmR is how
## much the idle clip (only) moves the right arm.
func apply(fltLegs: float, fltSpine: float, fltArmL: float, fltArmR: float, fltCrouch: float) -> void:
	var fltGroupArray := [fltLegs, fltSpine, fltArmL, fltArmR]
	var fltLocomotion := _fltIdleWeight + _fltWalkWeight + _fltRunWeight
	var fltAttackWeight := attack_weight()
	_fltArmRWeight = fltArmR * _fltIdleWeight if objIdle else 0.0
	var fltIdleTimeIn := _time_in(objIdle, _fltIdleTime) if objIdle else 0.0
	for intBone in _intGroupArray.size():
		var intGroup := _intGroupArray[intBone]
		var objCode := nodSkeleton.get_bone_pose_rotation(intBone)
		var objOut := objCode
		var fltWeight: float = fltGroupArray[intGroup] * fltLocomotion
		if intGroup == GROUP_ARM_R:
			# the bat arm: the idle clip only, walk and run keep the carry pose
			if _fltArmRWeight > 0.001 and objIdle.intTrackArray[intBone] != -1:
				objOut = objCode.slerp(objIdle.rotation(intBone, fltIdleTimeIn), _fltArmRWeight)
		elif fltWeight > 0.001:
			var objLoco := _locomotion(intBone, objCode)
			objOut = objCode.slerp(objLoco, fltWeight)
		if fltAttackWeight > 0.0 and intGroup != GROUP_LEGS and objAttack.intTrackArray[intBone] != -1:
			objOut = objOut.slerp(objAttack.rotation(intBone, _fltAttackTime), fltAttackWeight)
		if objOut != objCode:
			nodSkeleton.set_bone_pose_rotation(intBone, objOut)
	if _intHips != -1 and fltLegs * fltLocomotion > 0.001:
		var vc3Code := nodSkeleton.get_bone_pose_position(_intHips)
		var vc3Clip := Vector3.ZERO
		var fltTotal := 0.0
		for objPair in [[objIdle, _fltIdleWeight, _fltIdleTime], [objWalk, _fltWalkWeight, -1.0], [objRun, _fltRunWeight, -1.0]]:
			var objClip: Clip = objPair[0]
			if objClip == null or objPair[1] <= 0.0 or objClip.intHipsTrack == -1:
				continue
			vc3Clip += objClip.resAnimation.position_track_interpolate(objClip.intHipsTrack, _time_in(objClip, objPair[2])) * objPair[1]
			fltTotal += objPair[1]
		if fltTotal > 0.0:
			vc3Clip = vc3Clip / fltTotal - Vector3(0.0, fltCrouch, 0.0)
			nodSkeleton.set_bone_pose_position(_intHips, vc3Code.lerp(vc3Clip, fltLegs * fltLocomotion))


## How much the idle clip moved the right arm (and so the bat) last apply().
func arm_r_weight() -> float:
	return _fltArmRWeight


## How much the attack clip is showing: 0 when none plays, easing in over
## its first 0.08 s and out over its last 0.15 s.
func attack_weight() -> float:
	if _fltAttackTime < 0.0:
		return 0.0
	return clampf(minf(_fltAttackTime / 0.08, (objAttack.fltLength - _fltAttackTime) / 0.15), 0.0, 1.0)


func _time_in(objClip: Clip, fltOwnTime: float) -> float:
	if fltOwnTime >= 0.0:
		return fposmod(fltOwnTime, objClip.fltLength)
	return _fltStepPhase * objClip.fltLength


## The idle/walk/run blend for one bone (objFallback where a clip doesn't
## move that bone).
func _locomotion(intBone: int, objFallback: Quaternion) -> Quaternion:
	var objOut := Quaternion.IDENTITY
	var fltTotal := 0.0
	for objPair in [[objIdle, _fltIdleWeight, _fltIdleTime], [objWalk, _fltWalkWeight, -1.0], [objRun, _fltRunWeight, -1.0]]:
		var objClip: Clip = objPair[0]
		var fltWeight: float = objPair[1]
		if objClip == null or fltWeight <= 0.0:
			continue
		var objRotation := objFallback if objClip.intTrackArray[intBone] == -1 else objClip.rotation(intBone, _time_in(objClip, objPair[2]))
		fltTotal += fltWeight
		objOut = objRotation if fltTotal == fltWeight else objOut.slerp(objRotation, fltWeight / fltTotal)
	return objOut if fltTotal > 0.0 else objFallback


func _find(nodPlayer: AnimationPlayer, strType: String, strName: String) -> Clip:
	var strPick := ""
	for strAnim in nodPlayer.get_animation_list():
		var resAnimation := nodPlayer.get_animation(strAnim)
		var strBare := String(strAnim).get_slice("/", String(strAnim).get_slice_count("/") - 1)
		if strName != "":
			if strBare == strName or String(strAnim) == strName:
				strPick = strAnim
				break
		elif resAnimation.get_meta(&"clip_type", "") == strType:
			strPick = strAnim
			break
	if strPick == "":
		return null
	var objClip := Clip.new()
	objClip.resAnimation = nodPlayer.get_animation(strPick)
	objClip.strName = strPick
	objClip.fltLength = maxf(objClip.resAnimation.length, 0.01)
	objClip.fltMoveSpeed = objClip.resAnimation.get_meta(&"move_speed", 0.0)
	if objClip.fltMoveSpeed < 0.05:
		objClip.fltMoveSpeed = {"walk": 1.5, "run": 4.5}.get(strType, 1.0)
	objClip.fltHitTime = objClip.resAnimation.get_meta(&"hit_time", -1.0)
	objClip.intTrackArray.resize(nodSkeleton.get_bone_count())
	objClip.intTrackArray.fill(-1)
	for intTrack in objClip.resAnimation.get_track_count():
		var intBone := nodSkeleton.find_bone(objClip.resAnimation.track_get_path(intTrack).get_concatenated_subnames())
		if intBone == -1:
			continue
		match objClip.resAnimation.track_get_type(intTrack):
			Animation.TYPE_ROTATION_3D:
				objClip.intTrackArray[intBone] = intTrack
			Animation.TYPE_POSITION_3D:
				if intBone == _intHips:
					objClip.intHipsTrack = intTrack
	return objClip


## Which part of the body a bone belongs to, from the nearest humanoid
## bone at or above it.
static func _group_of(objRig: HumanoidRig, intBone: int) -> int:
	var intCurrent := intBone
	while intCurrent != -1:
		var strProfile := String(objRig.dicBoneToProfile.get(intCurrent, &""))
		if strProfile == "Hips" or strProfile.contains("Leg") or strProfile.contains("Foot") or strProfile.contains("Toes"):
			return GROUP_LEGS
		if strProfile.begins_with("Left") and strProfile != "":
			return GROUP_ARM_L
		if strProfile.begins_with("Right") and strProfile != "":
			return GROUP_ARM_R
		if strProfile != "":
			return GROUP_SPINE
		intCurrent = objRig.nodSkeleton.get_bone_parent(intCurrent)
	return GROUP_LEGS
