class_name PlayerClips
extends RefCounted
## Plays tagged animation clips (from the Animation Manager) on the player,
## layered over the code poses in PlayerPose:
##   - idle, walk and run blend by ground speed, walk and run in step with
##     each other and played faster or slower to match the speed (using each
##     clip's "move_speed" tag, so the feet don't slide)
##   - the clips drive the legs and hips always, the spine, head and right
##     arm when not fighting, and the left arm when it isn't busy. The
##     weapon rides the right hand, so the right arm can be held in a hold
##     clip's pose (the idle by default) while walking and running, so an
##     unarmed walk doesn't swing the weapon into the body
##   - a tagged attack clip, when one is playing, drives the whole upper body.
##     Every tagged attack (with a hit time) is used: quick swings take turns
##     through them, and the charged swing winds one up while the button is
##     held (the clip pauses just before its hit) and lets it go on release.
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
## The clip whose right arm pose holds the weapon while moving (null = the
## arm swings with walk and run).
var objHold: Clip
## How firmly the hold clip holds the right arm while moving (0..1).
var fltHold := 1.0
## Attack clips the quick swing takes turns through, in name order.
var objAttackArray: Array[Clip] = []
## The attack clip the charged swing uses (null = the code pose).
var objHeavy: Clip
## Fastest a walk or run clip is sped up to keep up with the player.
var fltRateMax := 1.6
var _intGroupArray := PackedInt32Array()
var _intHips := -1
var _fltIdleTime := 0.0
var _fltStepPhase := 0.0  # 0..1 through the walk/run cycle
var _fltWalkWeight := 0.0
var _fltRunWeight := 0.0
var _fltIdleWeight := 0.0
var _objAttack: Clip  # the attack clip playing, null when none
var _fltAttackTime := -1.0
var _fltAttackRate := 1.0
var _fltAttackAge := 0.0  # real seconds since it started, for the ease in
var _fltArmRWeight := 0.0  # how much the clips moved the right arm last apply()


## nodPlayer's clips by type, with any names given taking priority
## ("" = the first clip tagged with that type; for "attack", every attack
## clip; "-" = none). dicNames "heavy" names the charged swing's clip
## ("" = the longest attack clip, "-" = keep the code pose); "hold" names
## the right arm's hold clip ("" = the idle clip, "-" = no hold).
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
	var strHold: String = dicNames.get("hold", "")
	if strHold == "":
		objHold = objIdle
	elif strHold != "-":
		var objFoundArray := _find_all(nodPlayer, "", strHold)
		objHold = objFoundArray[0] if not objFoundArray.is_empty() else objIdle
	# an attack needs a hit time to time the hit against
	for objClip in _find_all(nodPlayer, "attack", dicNames.get("attack", "")):
		if objClip.fltHitTime >= 0.0:
			objAttackArray.append(objClip)
		else:
			push_warning("Attack clip %s has no hit time, so it isn't used: set one in the Animation Manager's Preview (Set hit here) and assign again." % objClip.strName)
	var strHeavy: String = dicNames.get("heavy", "")
	if strHeavy == "":
		for objClip in objAttackArray:
			if objHeavy == null or objClip.fltHitTime > objHeavy.fltHitTime:
				objHeavy = objClip  # the longest wind-up
	elif strHeavy != "-":
		for objClip in _find_all(nodPlayer, "attack", strHeavy):
			if objClip.fltHitTime >= 0.0:
				objHeavy = objClip


func has_any() -> bool:
	return objIdle != null or objWalk != null or objRun != null or not objAttackArray.is_empty()


func summary() -> String:
	var strPartArray := PackedStringArray()
	for objClip in [objIdle, objWalk, objRun]:
		if objClip:
			strPartArray.append(objClip.strName)
	for objClip in objAttackArray:
		strPartArray.append(objClip.strName)
	if objHeavy:
		strPartArray.append("charged: " + objHeavy.strName)
	return ", ".join(strPartArray) if not strPartArray.is_empty() else "none"


## Start attack clip number intIndex (taking turns through them; fltRate > 1
## plays it faster). Returns its hit time and length in real seconds, or an
## empty dictionary if there are no attack clips.
func start_attack(intIndex: int, fltRate := 1.0) -> Dictionary:
	if objAttackArray.is_empty():
		return {}
	_begin(objAttackArray[posmod(intIndex, objAttackArray.size())], fltRate)
	return {"hit": _objAttack.fltHitTime / fltRate, "end": _objAttack.fltLength / fltRate}


## Start winding up the charged swing's clip: it stays paused at the start
## until wind_attack() moves it on. Returns false when there is no clip.
func start_wind() -> bool:
	if objHeavy == null:
		return false
	_begin(objHeavy, 0.0)
	return true


## How far through the wind-up (0..1, the charge): the clip runs to just
## before its hit, fltLead clip seconds early, and holds there.
func wind_attack(fltAmount: float, fltLead := 0.15) -> void:
	if _objAttack == null:
		return
	var fltHold := maxf(_objAttack.fltHitTime - fltLead, 0.0)
	_fltAttackTime = fltHold * smoothstep(0.0, 1.0, clampf(fltAmount, 0.0, 1.0))


## Let the wound-up clip go at fltRate. Returns the time to its hit and to
## its end in real seconds, or an empty dictionary when nothing is wound.
func release_attack(fltRate: float) -> Dictionary:
	if _objAttack == null or _fltAttackTime < 0.0:
		return {}
	_fltAttackRate = fltRate
	return {
		"hit": maxf(_objAttack.fltHitTime - _fltAttackTime, 0.0) / fltRate,
		"end": maxf(_objAttack.fltLength - _fltAttackTime, 0.01) / fltRate,
	}


func stop_attack() -> void:
	_objAttack = null
	_fltAttackTime = -1.0


func _begin(objClip: Clip, fltRate: float) -> void:
	_objAttack = objClip
	_fltAttackTime = 0.0
	_fltAttackRate = fltRate
	_fltAttackAge = 0.0


func attacking() -> bool:
	return _fltAttackTime >= 0.0


## Move the clips on. fltSpeed is the player's ground speed in m/s.
func advance(fltDelta: float, fltSpeed: float) -> void:
	_fltIdleTime += fltDelta
	if _objAttack:
		_fltAttackAge += fltDelta
		_fltAttackTime += fltDelta * _fltAttackRate
		if _fltAttackTime >= _objAttack.fltLength:
			stop_attack()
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
## pose's hip drop (metres), kept on top of the clip's hips. The right arm
## (fltArmR) follows the walk/run blend, held towards objHold's arm by
## fltHold. An attack clip drives the whole upper body over all of it.
func apply(fltLegs: float, fltSpine: float, fltArmL: float, fltArmR: float, fltCrouch: float) -> void:
	var fltGroupArray := [fltLegs, fltSpine, fltArmL, fltArmR]
	var fltLocomotion := _fltIdleWeight + _fltWalkWeight + _fltRunWeight
	var fltAttackWeight := attack_weight()
	var fltHoldWeight := fltHold if objHold else 0.0
	var fltArmRClip := fltArmR * maxf(fltLocomotion, fltHoldWeight)
	var fltHoldTimeIn := _time_in(objHold, _fltIdleTime) if objHold else 0.0
	for intBone in _intGroupArray.size():
		var intGroup := _intGroupArray[intBone]
		var objCode := nodSkeleton.get_bone_pose_rotation(intBone)
		var objOut := objCode
		var fltWeight: float = fltGroupArray[intGroup] * fltLocomotion
		if intGroup == GROUP_ARM_R:
			# the weapon arm: walk/run, held still by the hold clip
			if fltArmRClip > 0.001:
				var objArm := _locomotion(intBone, objCode) if fltLocomotion > 0.001 else objCode
				if fltHoldWeight > 0.001 and objHold.intTrackArray[intBone] != -1:
					objArm = objArm.slerp(objHold.rotation(intBone, fltHoldTimeIn), fltHoldWeight)
				objOut = objCode.slerp(objArm, fltArmRClip)
		elif fltWeight > 0.001:
			var objLoco := _locomotion(intBone, objCode)
			objOut = objCode.slerp(objLoco, fltWeight)
		if fltAttackWeight > 0.0 and intGroup != GROUP_LEGS and _objAttack.intTrackArray[intBone] != -1:
			objOut = objOut.slerp(_objAttack.rotation(intBone, _fltAttackTime), fltAttackWeight)
		if objOut != objCode:
			nodSkeleton.set_bone_pose_rotation(intBone, objOut)
	# how much of the right arm (and so the weapon) the clips hold
	_fltArmRWeight = 1.0 - (1.0 - fltArmRClip) * (1.0 - fltAttackWeight)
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


## How much the clips held the right arm (and so the weapon) last apply():
## 0 = all code pose, 1 = all clip.
func arm_r_weight() -> float:
	return _fltArmRWeight


## How much the attack clip is showing: 0 when none plays, easing in over
## its first 0.08 s and out over its last 0.15 s (of the clip).
func attack_weight() -> float:
	if _objAttack == null:
		return 0.0
	return clampf(minf(_fltAttackAge / 0.08, (_objAttack.fltLength - _fltAttackTime) / 0.15), 0.0, 1.0)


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


## The first clip of strType (or the one named strName).
func _find(nodPlayer: AnimationPlayer, strType: String, strName: String) -> Clip:
	var objFoundArray := _find_all(nodPlayer, strType, strName)
	return objFoundArray[0] if not objFoundArray.is_empty() else null


## Every clip tagged strType, or just the one named strName ("-" = none).
## The name can be given with or without its library ("swing" or
## "tagged/swing").
func _find_all(nodPlayer: AnimationPlayer, strType: String, strName: String) -> Array[Clip]:
	var objFoundArray: Array[Clip] = []
	if strName == "-":
		return objFoundArray
	var strAnimArray := Array(nodPlayer.get_animation_list())
	strAnimArray.sort()
	for strAnim in strAnimArray:
		var resAnimation := nodPlayer.get_animation(strAnim)
		var strBare := String(strAnim).get_slice("/", String(strAnim).get_slice_count("/") - 1)
		if strName != "":
			if strBare == strName or String(strAnim) == strName:
				objFoundArray.append(_make_clip(nodPlayer, strAnim, strType))
				break
		elif resAnimation.get_meta(&"clip_type", "") == strType:
			objFoundArray.append(_make_clip(nodPlayer, strAnim, strType))
	if strName != "" and objFoundArray.is_empty():
		push_warning("Player clip \"%s\" not found in %s" % [strName, nodPlayer.name])
	return objFoundArray


func _make_clip(nodPlayer: AnimationPlayer, strPick: String, strType: String) -> Clip:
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
