@tool
class_name HumanoidRig
extends RefCounted
## A Skeleton3D seen as a humanoid, so clips can move between rigs.
##
## Each bone the rig has is matched to a humanoid bone, using the names of
## Godot's SkeletonProfileHumanoid (Hips, Spine, LeftUpperArm, ...). Mixamo
## (mixamorig_LeftArm), Synty/Unreal (UpperArm_L, calf_l) and rigs already
## retargeted by Godot's importer are recognised by name. A BoneMap resource
## (with a SkeletonProfileHumanoid) can be given instead to set the matches
## by hand, e.g. for a rig with unusual names.
##
## The rig also gets a canonical frame worked out from its rest pose: X to
## the character's left, Y up, Z forward. Clips are stored in that frame,
## so it doesn't matter which way a rig was facing or lying when exported.

## Rig scale: metres per skeleton unit (0.01 for a centimetre Mixamo rig
## under a x100 node). Set by whoever makes the rig, from the node chain.
var fltMetresPerUnit := 1.0
var nodSkeleton: Skeleton3D
## Humanoid bone name -> bone index, and back.
var dicProfileToBone := {}
var dicBoneToProfile := {}
## Canonical frame -> skeleton space (columns: left, up, forward).
var trnCanonical := Basis.IDENTITY
## Hip to ankle along the left leg, in skeleton units.
var fltLegLength := 1.0
## Rest pose in the canonical frame, by bone index: global rotation and
## position (skeleton units).
var trnRestArray: Array[Basis] = []
var vc3RestArray := PackedVector3Array()
var intOrderArray := PackedInt32Array()

static var _dicAliases := {}
static var _strProfileArray: Array[StringName] = []
static var _dicProfileParent := {}


func _init(nodSkeletonIn: Skeleton3D, resBoneMap: BoneMap = null, fltMetresPerUnitIn := 1.0) -> void:
	nodSkeleton = nodSkeletonIn
	fltMetresPerUnit = fltMetresPerUnitIn
	_build_tables()
	if resBoneMap != null and resBoneMap.profile != null:
		for strProfile in _strProfileArray:
			var strBone := String(resBoneMap.get_skeleton_bone_name(strProfile))
			var intBone := nodSkeleton.find_bone(strBone) if strBone != "" else -1
			if intBone != -1:
				dicProfileToBone[strProfile] = intBone
	else:
		for intBone in nodSkeleton.get_bone_count():
			var strProfile: StringName = _dicAliases.get(normalise(nodSkeleton.get_bone_name(intBone)), &"")
			if strProfile != &"" and not dicProfileToBone.has(strProfile):
				dicProfileToBone[strProfile] = intBone
	for strProfile in dicProfileToBone:
		dicBoneToProfile[dicProfileToBone[strProfile]] = strProfile
	intOrderArray = parents_first(nodSkeleton)
	_build_frame()


## Lower case, with rig prefixes like "mixamorig:" and "DEF-" dropped.
static func normalise(strName: String) -> String:
	var strOut := strName.to_lower().replace(" ", "_")
	var objRegex := RegEx.new()
	objRegex.compile("^(mixamorig\\d*[:_]?|def[-_]|bip0*1_|armature[:_|])")
	return objRegex.sub(strOut, "")


## Every humanoid bone name, in profile order (parents first).
static func profile_bones() -> Array[StringName]:
	_build_tables()
	return _strProfileArray


static func profile_parent(strProfile: StringName) -> StringName:
	_build_tables()
	return _dicProfileParent.get(strProfile, &"")


func has(strProfile: StringName) -> bool:
	return dicProfileToBone.has(strProfile)


func bone(strProfile: StringName) -> int:
	return dicProfileToBone.get(strProfile, -1)


## Humanoid bones this rig is missing that clips usually need.
func missing_core() -> PackedStringArray:
	var strOutArray := PackedStringArray()
	for strProfile in ["Hips", "Spine", "Neck", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand",
			"RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
			"RightUpperLeg", "RightLowerLeg", "RightFoot"]:
		if not dicProfileToBone.has(StringName(strProfile)):
			strOutArray.append(strProfile)
	return strOutArray


## A BoneMap holding this rig's matches, to save and fix by hand.
func to_bone_map() -> BoneMap:
	var resMap := BoneMap.new()
	resMap.profile = SkeletonProfileHumanoid.new()
	for strProfile in dicProfileToBone:
		resMap.set_skeleton_bone_name(strProfile, nodSkeleton.get_bone_name(dicProfileToBone[strProfile]))
	return resMap


## The child bone used to say which way strProfile points, chosen so that
## both dicHasA and dicHasB (humanoid bone name -> anything, e.g. a rig's
## dicProfileToBone and a clip's dicRestPositions) have it. The end of a
## chain (head, toes, finger tips) has none, and neither do the hips.
static func main_child(strProfile: StringName, dicHasA: Dictionary, dicHasB: Dictionary) -> StringName:
	_build_tables()
	var strPreferArray: Array = {
		&"UpperChest": [&"Neck"], &"Chest": [&"UpperChest", &"Neck"], &"Spine": [&"Chest", &"UpperChest", &"Neck"],
		&"LeftHand": [&"LeftMiddleProximal", &"LeftIndexProximal", &"LeftRingProximal"],
		&"RightHand": [&"RightMiddleProximal", &"RightIndexProximal", &"RightRingProximal"],
	}.get(strProfile, [])
	if strPreferArray.is_empty() and strProfile != &"Hips":
		for strOther in _strProfileArray:
			if _dicProfileParent.get(strOther, &"") == strProfile and not String(strOther).ends_with("Eye") and strOther != &"Jaw":
				strPreferArray.append(strOther)
	for strChild in strPreferArray:
		if dicHasA.has(strChild) and dicHasB.has(strChild):
			return strChild
	return &""


static func parents_first(nodSkeletonIn: Skeleton3D) -> PackedInt32Array:
	var intOutArray := PackedInt32Array()
	var intPendingArray := []
	for intBone in nodSkeletonIn.get_bone_count():
		if nodSkeletonIn.get_bone_parent(intBone) == -1:
			intPendingArray.append(intBone)
	while not intPendingArray.is_empty():
		var intBone: int = intPendingArray.pop_front()
		intOutArray.append(intBone)
		for intChild in nodSkeletonIn.get_bone_children(intBone):
			intPendingArray.append(intChild)
	return intOutArray


## Metres per unit of a skeleton inside a scene: the scale of every node
## between it and the scene root. This is the "x100 fix": Blender-made
## Mixamo FBXs put the armature under a node scaled by 100 (or 0.01), and
## the clips are measured through that scale so they come out in metres.
static func metres_per_unit(nodSkeletonIn: Node3D, nodRoot: Node) -> float:
	var trnChain := Transform3D.IDENTITY
	var nodCurrent: Node = nodSkeletonIn
	while nodCurrent != null and nodCurrent != nodRoot:
		if nodCurrent is Node3D:
			trnChain = (nodCurrent as Node3D).transform * trnChain
		nodCurrent = nodCurrent.get_parent()
	return trnChain.basis.get_scale().x


func _build_frame() -> void:
	var intBoneCount := nodSkeleton.get_bone_count()
	var trnGlobalArray: Array[Transform3D] = []
	trnGlobalArray.resize(intBoneCount)
	for intBone in intOrderArray:
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var trnLocal := nodSkeleton.get_bone_rest(intBone)
		trnGlobalArray[intBone] = trnLocal if intParent == -1 else trnGlobalArray[intParent] * trnLocal
	var vc3Up := Vector3.UP
	var vc3Left := Vector3.RIGHT  # imported humanoids face +Z, so their left is +X
	if has(&"Hips") and has(&"Head"):
		vc3Up = (trnGlobalArray[bone(&"Head")].origin - trnGlobalArray[bone(&"Hips")].origin).normalized()
	if has(&"LeftUpperLeg") and has(&"RightUpperLeg"):
		vc3Left = trnGlobalArray[bone(&"LeftUpperLeg")].origin - trnGlobalArray[bone(&"RightUpperLeg")].origin
	elif has(&"LeftUpperArm") and has(&"RightUpperArm"):
		vc3Left = trnGlobalArray[bone(&"LeftUpperArm")].origin - trnGlobalArray[bone(&"RightUpperArm")].origin
	vc3Left = (vc3Left - vc3Up * vc3Left.dot(vc3Up)).normalized()
	if vc3Left.is_zero_approx():
		vc3Left = Vector3.RIGHT
	trnCanonical = Basis(vc3Left, vc3Up, vc3Left.cross(vc3Up))
	var trnToCanonical := trnCanonical.inverse()
	trnRestArray.resize(intBoneCount)
	vc3RestArray.resize(intBoneCount)
	for intBone in intBoneCount:
		trnRestArray[intBone] = trnToCanonical * trnGlobalArray[intBone].basis.orthonormalized()
		vc3RestArray[intBone] = trnToCanonical * trnGlobalArray[intBone].origin
	fltLegLength = 1.0
	if has(&"LeftUpperLeg") and has(&"LeftLowerLeg") and has(&"LeftFoot"):
		var vc3Hip := vc3RestArray[bone(&"LeftUpperLeg")]
		var vc3Knee := vc3RestArray[bone(&"LeftLowerLeg")]
		var vc3Ankle := vc3RestArray[bone(&"LeftFoot")]
		fltLegLength = maxf(vc3Hip.distance_to(vc3Knee) + vc3Knee.distance_to(vc3Ankle), 0.0001)
	elif has(&"Hips"):
		fltLegLength = maxf(absf(vc3RestArray[bone(&"Hips")].y), 0.0001)


static func _build_tables() -> void:
	if not _strProfileArray.is_empty():
		return
	var resProfile := SkeletonProfileHumanoid.new()
	for intBone in resProfile.bone_size:
		var strName := resProfile.get_bone_name(intBone)
		_strProfileArray.append(strName)
		_dicProfileParent[strName] = resProfile.get_bone_parent(intBone)
		_dicAliases[String(strName).to_lower()] = strName
	var dicCentre := {
		"Hips": ["hips", "pelvis", "hip"],
		"Spine": ["spine", "spine_01", "spine01"],
		"Chest": ["spine1", "spine_02", "spine02", "chest"],
		"UpperChest": ["spine2", "spine_03", "spine03", "upperchest", "upper_chest"],
		"Neck": ["neck", "neck_01", "neck01", "neck1"],
		"Head": ["head"],
		"Jaw": ["jaw"],
	}
	for strProfile in dicCentre:
		for strAlias in dicCentre[strProfile]:
			_dicAliases[strAlias] = StringName(strProfile)
	# per side: profile suffix -> aliases with {s} = l/r and {S} = left/right
	var dicSided := {
		"Shoulder": ["{S}shoulder", "clavicle_{s}", "shoulder_{s}", "{s}_clavicle"],
		"UpperArm": ["{S}arm", "upperarm_{s}", "upper_arm_{s}", "{s}_upperarm"],
		"LowerArm": ["{S}forearm", "lowerarm_{s}", "forearm_{s}", "lower_arm_{s}", "{s}_forearm"],
		"Hand": ["{S}hand", "hand_{s}", "{s}_hand"],
		"ThumbMetacarpal": ["{S}handthumb1", "thumb_01_{s}", "thumb_metacarpal_{s}"],
		"ThumbProximal": ["{S}handthumb2", "thumb_02_{s}"],
		"ThumbDistal": ["{S}handthumb3", "thumb_03_{s}"],
		"IndexProximal": ["{S}handindex1", "indexfinger_01_{s}", "index_01_{s}"],
		"IndexIntermediate": ["{S}handindex2", "indexfinger_02_{s}", "index_02_{s}"],
		"IndexDistal": ["{S}handindex3", "indexfinger_03_{s}", "index_03_{s}"],
		# Synty's "finger" bones are the other three fingers as one mitten
		"MiddleProximal": ["{S}handmiddle1", "middle_01_{s}", "finger_01_{s}"],
		"MiddleIntermediate": ["{S}handmiddle2", "middle_02_{s}", "finger_02_{s}"],
		"MiddleDistal": ["{S}handmiddle3", "middle_03_{s}", "finger_03_{s}"],
		"RingProximal": ["{S}handring1", "ring_01_{s}"],
		"RingIntermediate": ["{S}handring2", "ring_02_{s}"],
		"RingDistal": ["{S}handring3", "ring_03_{s}"],
		"LittleProximal": ["{S}handpinky1", "pinky_01_{s}"],
		"LittleIntermediate": ["{S}handpinky2", "pinky_02_{s}"],
		"LittleDistal": ["{S}handpinky3", "pinky_03_{s}"],
		"UpperLeg": ["{S}upleg", "thigh_{s}", "upperleg_{s}", "{s}_thigh"],
		"LowerLeg": ["{S}leg", "calf_{s}", "shin_{s}", "lowerleg_{s}", "{s}_calf"],
		"Foot": ["{S}foot", "foot_{s}", "{s}_foot"],
		"Toes": ["{S}toebase", "ball_{s}", "toes_{s}", "{s}_toe"],
	}
	for strSideArray in [["Left", "l", "left"], ["Right", "r", "right"]]:
		for strPart in dicSided:
			for strAlias in dicSided[strPart]:
				var strKey: String = String(strAlias).replace("{s}", strSideArray[1]).replace("{S}", strSideArray[2])
				_dicAliases[strKey] = StringName(strSideArray[0] + strPart)
