@tool
class_name ClipBaker
extends RefCounted
## Puts HumanoidClips onto a rig: bakes each clip into an Animation for
## that rig's skeleton and stores it in the scene's "tagged" animation
## library, on the scene's AnimationPlayer.
##
## Retargeting, per frame and humanoid bone:
##   1. how far the source bone has turned from its own rest pose (in the
##      canonical frame, so rigs facing different ways agree)
##   2. that turn applied to the target bone, after first lining the target
##      bone up with the direction the source bone had at rest. That second
##      step is what lets a T-pose clip drive an A-pose rig (Mixamo vs Synty)
##      without the arms ending up 45 degrees off.
## The hips' movement is scaled by leg length, so a short rig takes shorter
## steps. Bones the clip doesn't know (extra spine bones, IK helpers) stay
## at rest under their parent.

const LIBRARY_NAME := &"tagged"
const PLAYER_NAME := "Animations"


## The skeleton in nodRoot that looks most like a humanoid.
static func find_skeleton(nodRoot: Node, resBoneMap: BoneMap = null) -> Skeleton3D:
	var nodBest: Skeleton3D = null
	var intBest := -1
	var nodCandidateArray := nodRoot.find_children("*", "Skeleton3D", true, false)
	if nodRoot is Skeleton3D:
		nodCandidateArray.push_front(nodRoot)
	for nodNode in nodCandidateArray:
		var objRig := HumanoidRig.new(nodNode as Skeleton3D, resBoneMap)
		if objRig.dicProfileToBone.size() > intBest:
			intBest = objRig.dicProfileToBone.size()
			nodBest = nodNode as Skeleton3D
	return nodBest


## The scene's own AnimationPlayer (not one inside an instanced model):
## the one called PLAYER_NAME if there is one, else the first.
static func find_player(nodRoot: Node) -> AnimationPlayer:
	var nodFound: AnimationPlayer = null
	for nodNode in nodRoot.find_children("*", "AnimationPlayer", true, true):
		if nodNode.name == PLAYER_NAME:
			return nodNode as AnimationPlayer
		if nodFound == null:
			nodFound = nodNode as AnimationPlayer
	return nodFound


## Bake one clip for a rig. strSkeletonPath is the track path from the
## AnimationPlayer's root node to the skeleton.
static func bake(resClip: HumanoidClip, objRig: HumanoidRig, strSkeletonPath: String) -> Animation:
	var nodSkeleton := objRig.nodSkeleton
	var resAnimation := Animation.new()
	resAnimation.length = resClip.fltLength
	resAnimation.step = 1.0 / resClip.fltFps
	resAnimation.loop_mode = Animation.LOOP_LINEAR if resClip.bolLoop else Animation.LOOP_NONE
	var intBoneCount := nodSkeleton.get_bone_count()

	# per target bone: the clip's bone it follows, the source rest turn
	# undone, and the line-up with the source's rest direction
	var strFollowArray: Array[StringName] = []
	strFollowArray.resize(intBoneCount)
	var trnSourceRestInvArray: Array[Basis] = []
	trnSourceRestInvArray.resize(intBoneCount)
	var trnAlignArray: Array[Basis] = []
	trnAlignArray.resize(intBoneCount)
	var intTrackArray := PackedInt32Array()
	intTrackArray.resize(intBoneCount)
	intTrackArray.fill(-1)
	for intBone in intBoneCount:
		var strProfile: StringName = objRig.dicBoneToProfile.get(intBone, &"")
		strFollowArray[intBone] = &""
		if strProfile == &"" or not resClip.dicRotationTracks.has(strProfile):
			continue
		strFollowArray[intBone] = strProfile
		trnSourceRestInvArray[intBone] = Basis(resClip.dicRestRotations[strProfile] as Quaternion).inverse()
		trnAlignArray[intBone] = Basis.IDENTITY
		var strChild := HumanoidRig.main_child(strProfile, objRig.dicProfileToBone, resClip.dicRestPositions)
		if strChild != &"":
			var vc3Target := (objRig.vc3RestArray[objRig.bone(strChild)] - objRig.vc3RestArray[intBone]).normalized()
			var vc3Source: Vector3 = ((resClip.dicRestPositions[strChild] as Vector3) - (resClip.dicRestPositions[strProfile] as Vector3)).normalized()
			trnAlignArray[intBone] = _arc(vc3Target, vc3Source)
		var intTrack := resAnimation.add_track(Animation.TYPE_ROTATION_3D)
		resAnimation.track_set_path(intTrack, "%s:%s" % [strSkeletonPath, nodSkeleton.get_bone_name(intBone)])
		intTrackArray[intBone] = intTrack

	var intHips := objRig.bone(&"Hips")
	var intHipsTrack := resAnimation.add_track(Animation.TYPE_POSITION_3D)
	resAnimation.track_set_path(intHipsTrack, "%s:%s" % [strSkeletonPath, nodSkeleton.get_bone_name(intHips)])
	var fltScale := objRig.fltLegLength / maxf(resClip.fltLegLength, 0.0001)  # target units per source metre
	var vc3SourceRestHips: Vector3 = resClip.dicRestPositions.get(&"Hips", resClip.vc3HipsArray[0])
	var vc3Drift := Vector3.ZERO
	if not resClip.bolRootMotion:
		vc3Drift = resClip.vc3HipsArray[resClip.intFrames - 1] - resClip.vc3HipsArray[0]
		vc3Drift.y = 0.0

	var trnPosedArray: Array[Basis] = []
	trnPosedArray.resize(intBoneCount)
	for intFrame in resClip.intFrames:
		var fltTime := minf(intFrame / resClip.fltFps, resClip.fltLength)
		for intBone in objRig.intOrderArray:
			var intParent := nodSkeleton.get_bone_parent(intBone)
			var trnPosed: Basis
			if strFollowArray[intBone] != &"":
				var trnTurn := Basis(resClip.rotation_at(strFollowArray[intBone], intFrame)) * trnSourceRestInvArray[intBone]
				trnPosed = trnTurn * trnAlignArray[intBone] * objRig.trnRestArray[intBone]
			elif intParent == -1:
				trnPosed = objRig.trnRestArray[intBone]
			else:
				trnPosed = trnPosedArray[intParent] * nodSkeleton.get_bone_rest(intBone).basis.orthonormalized()
			trnPosedArray[intBone] = trnPosed
			if intTrackArray[intBone] != -1:
				var trnLocal := objRig.trnCanonical * trnPosed if intParent == -1 else trnPosedArray[intParent].inverse() * trnPosed
				resAnimation.rotation_track_insert_key(intTrackArray[intBone], fltTime, trnLocal.orthonormalized().get_rotation_quaternion())
		var vc3Source := resClip.vc3HipsArray[intFrame] - vc3Drift * (fltTime / resClip.fltLength)
		var vc3Hips := objRig.vc3RestArray[intHips] + (vc3Source - vc3SourceRestHips) * fltScale
		var vc3Skeleton := objRig.trnCanonical * vc3Hips
		var intHipsParent := nodSkeleton.get_bone_parent(intHips)
		if intHipsParent != -1:
			vc3Skeleton = nodSkeleton.get_bone_global_rest(intHipsParent).affine_inverse() * vc3Skeleton
		resAnimation.position_track_insert_key(intHipsTrack, fltTime, vc3Skeleton)

	var fltMoveSpeed := resClip.fltMoveSpeed * fltScale * objRig.fltMetresPerUnit
	resAnimation.set_meta(&"clip_type", resClip.strType)
	resAnimation.set_meta(&"move_speed", fltMoveSpeed)
	resAnimation.set_meta(&"hit_time", resClip.fltHitTime)
	resAnimation.set_meta(&"root_motion", resClip.bolRootMotion)
	resAnimation.set_meta(&"source_clip", resClip.resource_path)
	if resClip.strType == "attack" and resClip.fltHitTime >= 0.0:
		resAnimation.add_marker(&"hit", minf(resClip.fltHitTime, resClip.fltLength))
	return resAnimation


## Trim a baked animation the way Godot's import options do, using
## dicOptions from AnimationManagerSettings.bake_options():
##   remove_immutable  drop bone tracks that never leave the bone's rest pose
##   optimize          drop keys the curve doesn't need (within the errors)
##   compress          store it compressed (smaller, slightly lossy, read-only)
## Returns how many tracks were removed.
static func trim(resAnimation: Animation, nodSkeleton: Skeleton3D, dicOptions: Dictionary, fltFps: float) -> int:
	var intRemoved := 0
	if dicOptions.get("remove_immutable", false):
		for intTrack in range(resAnimation.get_track_count() - 1, -1, -1):
			if _is_immutable(resAnimation, intTrack, nodSkeleton):
				resAnimation.remove_track(intTrack)
				intRemoved += 1
	if dicOptions.get("optimize", false):
		resAnimation.optimize(float(dicOptions.get("velocity_error", 0.01)), float(dicOptions.get("angular_error", 0.01)), int(dicOptions.get("precision_error", 3)))
	if dicOptions.get("compress", false):
		resAnimation.compress(int(dicOptions.get("page_size", 8)) * 1024, maxi(roundi(fltFps), 1))
	return intRemoved


## True when every key of a bone rotation or position track equals the
## bone's rest value, so the track does nothing.
static func _is_immutable(resAnimation: Animation, intTrack: int, nodSkeleton: Skeleton3D) -> bool:
	var intType := resAnimation.track_get_type(intTrack)
	if intType != Animation.TYPE_ROTATION_3D and intType != Animation.TYPE_POSITION_3D:
		return false
	var intBone := nodSkeleton.find_bone(String(resAnimation.track_get_path(intTrack).get_concatenated_subnames()))
	var intKeyCount := resAnimation.track_get_key_count(intTrack)
	if intBone == -1 or intKeyCount == 0:
		return false
	var trnRest := nodSkeleton.get_bone_rest(intBone)
	if intType == Animation.TYPE_ROTATION_3D:
		var objRestRotation := trnRest.basis.orthonormalized().get_rotation_quaternion()
		for intKey in intKeyCount:
			var objRotation := resAnimation.track_get_key_value(intTrack, intKey) as Quaternion
			if absf(objRotation.dot(objRestRotation)) < 0.9999999:
				return false
		return true
	for intKey in intKeyCount:
		var vc3Position := resAnimation.track_get_key_value(intTrack, intKey) as Vector3
		if not vc3Position.is_equal_approx(trnRest.origin):
			return false
	return true


## Assign clips to the rig in nodRoot (an instance of a scene, or the
## scene open in the editor). Adds an AnimationPlayer called PLAYER_NAME if
## the scene has none, and a "tagged" library saved at strLibraryPath if
## the player has none. dicReport gets: skeleton, bones, missing, added,
## player_added, tracks_removed, error. dicOptions trims each animation
## (see trim()); left empty it uses the Project Settings. Returns false on
## failure.
static func assign(nodRoot: Node, resClipArray: Array, resBoneMap: BoneMap, strLibraryPath: String, dicReport: Dictionary, dicOptions: Dictionary = {}) -> bool:
	if dicOptions.is_empty():
		dicOptions = AnimationManagerSettings.bake_options()
	var nodSkeleton := find_skeleton(nodRoot, resBoneMap)
	if nodSkeleton == null:
		dicReport.error = "no Skeleton3D in the scene"
		return false
	var objRig := HumanoidRig.new(nodSkeleton, resBoneMap, HumanoidRig.metres_per_unit(nodSkeleton, nodRoot))
	dicReport.skeleton = String(nodRoot.get_path_to(nodSkeleton))
	dicReport.bones = objRig.dicProfileToBone.size()
	dicReport.missing = objRig.missing_core()
	if not objRig.has(&"Hips"):
		dicReport.error = "can't find the hips on %s (give it a bone map)" % nodSkeleton.name
		return false
	var nodPlayer := find_player(nodRoot)
	dicReport.player_added = false
	if nodPlayer == null:
		nodPlayer = AnimationPlayer.new()
		nodPlayer.name = PLAYER_NAME
		nodRoot.add_child(nodPlayer, true)
		nodPlayer.owner = nodRoot
		dicReport.player_added = true
	var resLibrary: AnimationLibrary
	if nodPlayer.has_animation_library(LIBRARY_NAME):
		resLibrary = nodPlayer.get_animation_library(LIBRARY_NAME)
	else:
		if ResourceLoader.exists(strLibraryPath):
			resLibrary = load(strLibraryPath) as AnimationLibrary
		if resLibrary == null:
			resLibrary = AnimationLibrary.new()
		nodPlayer.add_animation_library(LIBRARY_NAME, resLibrary)
		dicReport.player_added = true  # the scene changed: it needs saving
	var nodBase := nodPlayer.get_node(nodPlayer.root_node)
	var strSkeletonPath := String(nodBase.get_path_to(nodSkeleton))
	var strAddedArray := PackedStringArray()
	var intTracksRemoved := 0
	for resClip in resClipArray:
		var resAnimation := bake(resClip as HumanoidClip, objRig, strSkeletonPath)
		intTracksRemoved += trim(resAnimation, nodSkeleton, dicOptions, (resClip as HumanoidClip).fltFps)
		var strName := StringName((resClip as HumanoidClip).strClipName)
		if resLibrary.has_animation(strName):
			resLibrary.remove_animation(strName)
		resLibrary.add_animation(strName, resAnimation)
		strAddedArray.append(String(strName))
	dicReport.added = strAddedArray
	dicReport.tracks_removed = intTracksRemoved
	var strSavePath := resLibrary.resource_path if resLibrary.resource_path != "" and not resLibrary.resource_path.contains("::") else strLibraryPath
	DirAccess.make_dir_recursive_absolute(strSavePath.get_base_dir())
	var intError := ResourceSaver.save(resLibrary, strSavePath)
	if intError != OK:
		dicReport.error = "couldn't save %s: %s" % [strSavePath, error_string(intError)]
		return false
	resLibrary.take_over_path(strSavePath)
	dicReport.library = strSavePath
	return true


## The library path used for a scene: <scene folder>/animations/<scene>_tagged.tres
static func library_path_for(strScenePath: String) -> String:
	return strScenePath.get_base_dir().path_join("animations").path_join(strScenePath.get_file().get_basename() + "_tagged.tres")


## Animations a scene's own AnimationPlayer has, with their tags:
## [{ "name", "type", "length", "hit_time", "move_speed" }]
static func list_assigned(nodRoot: Node) -> Array[Dictionary]:
	var dicOutArray: Array[Dictionary] = []
	for nodNode in nodRoot.find_children("*", "AnimationPlayer", true, false):
		var nodPlayer := nodNode as AnimationPlayer
		for strName in nodPlayer.get_animation_list():
			var resAnimation := nodPlayer.get_animation(strName)
			dicOutArray.append({
				"name": String(strName), "type": resAnimation.get_meta(&"clip_type", "untagged"),
				"length": resAnimation.length, "hit_time": resAnimation.get_meta(&"hit_time", -1.0),
				"move_speed": resAnimation.get_meta(&"move_speed", 0.0),
			})
	return dicOutArray


static func _arc(vc3From: Vector3, vc3To: Vector3) -> Basis:
	if vc3From.is_zero_approx() or vc3To.is_zero_approx() or vc3From.dot(vc3To) > 0.99999:
		return Basis.IDENTITY
	if vc3From.dot(vc3To) < -0.99999:
		var vc3Axis := vc3From.cross(Vector3.UP if absf(vc3From.y) < 0.9 else Vector3.RIGHT).normalized()
		return Basis(vc3Axis, PI)
	return Basis(Quaternion(vc3From, vc3To))


## Remove animations (by full name, "tagged/walk") from the scene's own
## AnimationPlayer and save their library. Only the "tagged" library is
## touched: other libraries belong to other tools. Returns the names
## removed; anything skipped goes in strSkippedArray.
static func remove_assigned(nodRoot: Node, strNameArray: Array, strSkippedArray: PackedStringArray) -> PackedStringArray:
	var strRemovedArray := PackedStringArray()
	var nodPlayer := find_player(nodRoot)
	if nodPlayer == null or not nodPlayer.has_animation_library(LIBRARY_NAME):
		strSkippedArray.append_array(PackedStringArray(strNameArray))
		return strRemovedArray
	var resLibrary := nodPlayer.get_animation_library(LIBRARY_NAME)
	for strFull in strNameArray:
		var strText := String(strFull)
		var strPrefix := String(LIBRARY_NAME) + "/"
		var strName := StringName(strText.substr(strPrefix.length())) if strText.begins_with(strPrefix) else &""
		if strName != &"" and resLibrary.has_animation(strName):
			resLibrary.remove_animation(strName)
			strRemovedArray.append(strText)
		else:
			strSkippedArray.append(strText)
	if not strRemovedArray.is_empty() and resLibrary.resource_path != "" and not resLibrary.resource_path.contains("::"):
		ResourceSaver.save(resLibrary, resLibrary.resource_path)
	return strRemovedArray
