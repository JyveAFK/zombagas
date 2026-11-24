@tool
class_name ClipExtractor
extends RefCounted
## Reads the animations inside an imported model (FBX, GLB, Blend or a
## scene) and turns them into rig-free HumanoidClips.
##
## Each clip is sampled frame by frame: the bone tracks are played on the
## model's own skeleton and every humanoid bone's global rotation is stored
## in the rig's canonical frame. Positions are measured through the nodes
## above the skeleton, so a Mixamo FBX whose armature sits under a x100
## node comes out in metres like everything else.

const FPS := 30.0


## Loads a model or scene file and returns a fresh instance (free it after).
static func instantiate(strPath: String) -> Node:
	var resScene := ResourceLoader.load(strPath, "PackedScene") as PackedScene
	return resScene.instantiate() if resScene else null


## Every animation in nodRoot's AnimationPlayers:
## [{ "player", "name", "length", "bone_tracks", "skeleton" }]
static func list_animations(nodRoot: Node) -> Array[Dictionary]:
	var dicOutArray: Array[Dictionary] = []
	var nodPlayerArray := nodRoot.find_children("*", "AnimationPlayer", true, false)
	if nodRoot is AnimationPlayer:
		nodPlayerArray.push_front(nodRoot)
	for nodNode in nodPlayerArray:
		var nodPlayer := nodNode as AnimationPlayer
		for strName in nodPlayer.get_animation_list():
			if strName == "RESET" or String(strName).ends_with("/RESET"):
				continue
			var resAnimation := nodPlayer.get_animation(strName)
			var dicTracks := _bone_tracks(nodPlayer, resAnimation)
			dicOutArray.append({
				"player": nodPlayer, "name": String(strName), "length": resAnimation.length,
				"bone_tracks": dicTracks.count, "skeleton": dicTracks.skeleton,
			})
	return dicOutArray


## A tidy clip name: the animation's own name unless it's a generic
## Mixamo/Blender one ("mixamo_com", "Take 001", "Armature|..."), then the
## file's name.
static func clip_name(strAnimation: String, strSourcePath: String, intAnimationCount: int) -> String:
	var strFile := strSourcePath.get_file().get_basename()
	var strLast := strAnimation.get_slice("/", strAnimation.get_slice_count("/") - 1)
	strLast = strLast.get_slice("|", strLast.get_slice_count("|") - 1)
	var strLower := strLast.to_lower()
	var bolGeneric := strLower.begins_with("mixamo") or strLower.begins_with("take") or strLower.begins_with("layer") \
			or strLower.begins_with("armature") or strLower == "" or strLower == "default"
	var strOut := strFile if bolGeneric or intAnimationCount == 1 else strLast
	if bolGeneric and intAnimationCount > 1:
		strOut = "%s_%s" % [strFile, strAnimation.md5_text().substr(0, 4)]
	return strOut.to_snake_case().replace(" ", "_").replace("-", "_").replace(".", "_")


## Sample one animation into a HumanoidClip. resBoneMap is optional (by
## name otherwise). Returns null with a reason in dicReport.error.
static func extract(nodPlayer: AnimationPlayer, strAnimation: String, resBoneMap: BoneMap, dicReport: Dictionary) -> HumanoidClip:
	var resAnimation := nodPlayer.get_animation(strAnimation)
	if resAnimation == null:
		dicReport.error = "no animation called " + strAnimation
		return null
	var dicTracks := _bone_tracks(nodPlayer, resAnimation)
	var nodSkeleton: Skeleton3D = dicTracks.skeleton
	if nodSkeleton == null:
		dicReport.error = "%s has no bone tracks" % strAnimation
		return null
	var nodRoot := nodPlayer.owner if nodPlayer.owner else nodPlayer.get_parent()
	var objRig := HumanoidRig.new(nodSkeleton, resBoneMap, HumanoidRig.metres_per_unit(nodSkeleton, nodRoot))
	if not objRig.has(&"Hips"):
		dicReport.error = "can't find the hips on %s (give it a bone map)" % nodSkeleton.name
		return null
	dicReport.missing = objRig.missing_core()

	var resClip := HumanoidClip.new()
	resClip.strSourceAnimation = strAnimation
	resClip.fltLength = maxf(resAnimation.length, 1.0 / FPS)
	resClip.fltFps = FPS
	resClip.intFrames = int(round(resClip.fltLength * FPS)) + 1
	resClip.fltLegLength = objRig.fltLegLength * objRig.fltMetresPerUnit
	resClip.bolLoop = resAnimation.loop_mode != Animation.LOOP_NONE
	for strProfile in objRig.dicProfileToBone:
		var intBone: int = objRig.dicProfileToBone[strProfile]
		resClip.dicRestRotations[strProfile] = objRig.trnRestArray[intBone].get_rotation_quaternion()
		resClip.dicRestPositions[strProfile] = objRig.vc3RestArray[intBone] * objRig.fltMetresPerUnit
		resClip.dicRotationTracks[strProfile] = PackedFloat32Array()

	# per bone: [position track, rotation track, scale track] (-1 = none)
	var intBoneCount := nodSkeleton.get_bone_count()
	var dicByBone: Dictionary = dicTracks.by_bone
	var trnToCanonical := objRig.trnCanonical.inverse()
	var trnGlobalArray: Array[Transform3D] = []
	trnGlobalArray.resize(intBoneCount)
	var intHips := objRig.bone(&"Hips")
	for intFrame in resClip.intFrames:
		var fltTime := minf(intFrame / FPS, resAnimation.length)
		for intBone in objRig.intOrderArray:
			var trnRest := nodSkeleton.get_bone_rest(intBone)
			var vc3Position := trnRest.origin
			var objRotation := trnRest.basis.get_rotation_quaternion()
			var vc3Scale := trnRest.basis.get_scale()
			var intTrackArray: Array = dicByBone.get(intBone, [-1, -1, -1])
			if intTrackArray[0] != -1:
				vc3Position = resAnimation.position_track_interpolate(intTrackArray[0], fltTime)
			if intTrackArray[1] != -1:
				objRotation = resAnimation.rotation_track_interpolate(intTrackArray[1], fltTime)
			if intTrackArray[2] != -1:
				vc3Scale = resAnimation.scale_track_interpolate(intTrackArray[2], fltTime)
			var trnLocal := Transform3D(Basis(objRotation).scaled(vc3Scale), vc3Position)
			var intParent := nodSkeleton.get_bone_parent(intBone)
			trnGlobalArray[intBone] = trnLocal if intParent == -1 else trnGlobalArray[intParent] * trnLocal
		for strProfile in objRig.dicProfileToBone:
			var trnGlobal := trnToCanonical * trnGlobalArray[objRig.dicProfileToBone[strProfile]].basis.orthonormalized()
			var objQuat := trnGlobal.get_rotation_quaternion()
			var fltTrackArray: PackedFloat32Array = resClip.dicRotationTracks[strProfile]
			fltTrackArray.append_array([objQuat.x, objQuat.y, objQuat.z, objQuat.w])
			resClip.dicRotationTracks[strProfile] = fltTrackArray
		resClip.vc3HipsArray.append(trnToCanonical * trnGlobalArray[intHips].origin * objRig.fltMetresPerUnit)

	# ground speed from the hips' travel
	var vc3Travel := resClip.vc3HipsArray[resClip.intFrames - 1] - resClip.vc3HipsArray[0]
	resClip.fltMoveSpeed = Vector2(vc3Travel.x, vc3Travel.z).length() / resClip.fltLength
	dicReport.bones = objRig.dicProfileToBone.size()
	dicReport.skeleton_bones = intBoneCount
	return resClip


## Extract and save into the clips folder (Project Settings). If a clip of that name exists already
## its tags (type, loop, root motion, hit time, speed) are kept, so a
## re-extract after a model update doesn't undo Inspector edits.
static func extract_to_file(nodPlayer: AnimationPlayer, strAnimation: String, strClipName: String, strType: String,
		strSourcePath: String, resBoneMap: BoneMap, dicReport: Dictionary) -> String:
	var resClip := extract(nodPlayer, strAnimation, resBoneMap, dicReport)
	if resClip == null:
		return ""
	resClip.strClipName = strClipName
	resClip.strSourcePath = strSourcePath
	var strPath := AnimationManagerSettings.clips_dir().path_join(strClipName + ".tres")
	var bolKept := false
	if ResourceLoader.exists(strPath):
		var resOld := ResourceLoader.load(strPath, "", ResourceLoader.CACHE_MODE_IGNORE) as HumanoidClip
		if resOld:
			resClip.strType = resOld.strType
			resClip.bolLoop = resOld.bolLoop
			resClip.bolRootMotion = resOld.bolRootMotion
			resClip.fltHitTime = resOld.fltHitTime
			resClip.fltMoveSpeed = resOld.fltMoveSpeed if resOld.fltMoveSpeed > 0.0 else resClip.fltMoveSpeed
			bolKept = true
	if not bolKept:
		resClip.strType = strType
		resClip.apply_type_defaults()
	DirAccess.make_dir_recursive_absolute(AnimationManagerSettings.clips_dir())
	if ResourceLoader.exists(strPath):
		# update the loaded copy in place so open Inspectors see the change
		var resCached := load(strPath) as HumanoidClip
		if resCached:
			for dicProperty in (resClip.get_script() as Script).get_script_property_list():
				if dicProperty.usage & PROPERTY_USAGE_STORAGE:
					resCached.set(dicProperty.name, resClip.get(dicProperty.name))
			resClip = resCached
	var intError := ResourceSaver.save(resClip, strPath)
	dicReport.kept_tags = bolKept
	if intError != OK:
		dicReport.error = "couldn't save %s: %s" % [strPath, error_string(intError)]
		return ""
	return strPath


## Every saved clip, sorted by type then name.
static func saved_clips() -> Array[HumanoidClip]:
	var resOutArray: Array[HumanoidClip] = []
	if not DirAccess.dir_exists_absolute(AnimationManagerSettings.clips_dir()):
		return resOutArray
	for strFile in DirAccess.get_files_at(AnimationManagerSettings.clips_dir()):
		if strFile.get_extension() in ["tres", "res"]:
			var resClip := load(AnimationManagerSettings.clips_dir().path_join(strFile)) as HumanoidClip
			if resClip:
				resOutArray.append(resClip)
	resOutArray.sort_custom(func(resA: HumanoidClip, resB: HumanoidClip) -> bool:
		var intA := AnimationManagerSettings.types().find(resA.strType)
		var intB := AnimationManagerSettings.types().find(resB.strType)
		return intA < intB if intA != intB else resA.strClipName < resB.strClipName)
	return resOutArray


## The skeleton an animation's bone tracks drive, how many tracks, and
## the track indices per bone.
static func _bone_tracks(nodPlayer: AnimationPlayer, resAnimation: Animation) -> Dictionary:
	var nodBase := nodPlayer.get_node_or_null(nodPlayer.root_node)
	var dicCountBySkeleton := {}
	var dicTracksBySkeleton := {}
	if nodBase == null:
		return {"skeleton": null, "count": 0, "by_bone": {}}
	for intTrack in resAnimation.get_track_count():
		var intType := resAnimation.track_get_type(intTrack)
		var intSlot := [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D].find(intType)
		if intSlot == -1:
			continue
		var objPath := resAnimation.track_get_path(intTrack)
		if objPath.get_subname_count() == 0:
			continue
		var nodTarget := nodBase.get_node_or_null(NodePath(objPath.get_concatenated_names()))
		var nodSkeleton := nodTarget as Skeleton3D
		if nodSkeleton == null:
			continue
		var intBone := nodSkeleton.find_bone(objPath.get_concatenated_subnames())
		if intBone == -1:
			continue
		dicCountBySkeleton[nodSkeleton] = dicCountBySkeleton.get(nodSkeleton, 0) + 1
		if not dicTracksBySkeleton.has(nodSkeleton):
			dicTracksBySkeleton[nodSkeleton] = {}
		var dicByBone: Dictionary = dicTracksBySkeleton[nodSkeleton]
		if not dicByBone.has(intBone):
			dicByBone[intBone] = [-1, -1, -1]
		dicByBone[intBone][intSlot] = intTrack
	var nodBest: Skeleton3D = null
	for nodSkeleton in dicCountBySkeleton:
		if nodBest == null or dicCountBySkeleton[nodSkeleton] > dicCountBySkeleton[nodBest]:
			nodBest = nodSkeleton
	if nodBest == null:
		return {"skeleton": null, "count": 0, "by_bone": {}}
	return {"skeleton": nodBest, "count": dicCountBySkeleton[nodBest], "by_bone": dicTracksBySkeleton[nodBest]}


## A name safe to use as a clip and file name.
static func clean_name(strName: String) -> String:
	var strOut := strName.strip_edges().replace(" ", "_").replace("-", "_").replace(".", "_")
	for strBad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "%"]:
		strOut = strOut.replace(strBad, "")
	return strOut


## Rename a saved clip and its file (walk.tres -> new_name.tres). Returns
## "" when done, or why not. Rigs keep the old name until it's assigned
## to them again.
static func rename_clip(resClip: HumanoidClip, strNewName: String) -> String:
	var strName := clean_name(strNewName)
	if strName == "":
		return "the name is empty"
	if strName == resClip.strClipName:
		return ""
	var strOldPath := resClip.resource_path
	var strNewPath := AnimationManagerSettings.clips_dir().path_join(strName + ".tres")
	if ResourceLoader.exists(strNewPath) or FileAccess.file_exists(strNewPath):
		return "there's already a clip called " + strName
	resClip.strClipName = strName
	var intError := ResourceSaver.save(resClip, strNewPath)
	if intError != OK:
		return "couldn't save %s: %s" % [strNewPath, error_string(intError)]
	resClip.take_over_path(strNewPath)
	if strOldPath != "" and strOldPath != strNewPath and FileAccess.file_exists(strOldPath):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(strOldPath))
	return ""


## Delete a saved clip's file (to the system trash where there is one).
## Returns "" when done, or why not.
static func delete_clip(resClip: HumanoidClip) -> String:
	var strPath := resClip.resource_path
	if strPath == "" or not FileAccess.file_exists(strPath):
		return "%s has no file" % resClip.strClipName
	var strGlobal := ProjectSettings.globalize_path(strPath)
	var intError := OS.move_to_trash(strGlobal)
	if intError != OK:
		intError = DirAccess.remove_absolute(strGlobal)
	if intError != OK:
		return "couldn't delete %s: %s" % [strPath, error_string(intError)]
	resClip.resource_path = ""
	return ""
