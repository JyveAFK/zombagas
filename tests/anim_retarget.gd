extends SceneTree
## Checks the Animation Manager's extract -> assign path headless:
##   godot --headless --path . -s res://tests/anim_retarget.gd
##
## 1. Extracts the zombie walk (Synty rig, T-pose rest) into a HumanoidClip.
## 2. Bakes it onto ThunderRock straight from its FBX (Mixamo rig, A-pose
##    rest, armature under a x100 node) and checks every bone points the
##    same way as on the zombie, frame by frame, and the hips move in
##    proportion to leg length.
## 3. Extracts that baked walk back out of the FBX's AnimationPlayer (so
##    through the x100 node) and checks it still matches.
## 4. Assigns to the player scene and checks the walk on the baked player
##    rig too, and that the feet stay on the ground.
## Fails (exit 1) if any bone is off by more than MAX_ERROR_DEG.

const MAX_ERROR_DEG := 3.0

var _intFailures := 0


func _init() -> void:
	var nodZombie := ClipExtractor.instantiate("res://zombies/zombie.tscn")
	var dicListArray := ClipExtractor.list_animations(nodZombie)
	print("zombie animations: ", dicListArray.map(func(dicA: Dictionary) -> String: return "%s (%d tracks)" % [dicA.name, dicA.bone_tracks]))
	var dicReport := {}
	var resWalk := ClipExtractor.extract(dicListArray[0].player, "walk", null, dicReport)
	_check(resWalk != null, "extract zombie walk: %s" % dicReport)
	if resWalk == null:
		quit(1)
		return
	print("walk: %d frames, %d humanoid bones, leg %.3f m, speed %.2f m/s, missing %s" % [
			resWalk.intFrames, dicReport.bones, resWalk.fltLegLength, resWalk.fltMoveSpeed, dicReport.missing])

	var objZombieSelf := HumanoidRig.new(ClipBaker.find_skeleton(nodZombie))
	_compare(resWalk, (dicListArray[0].player as AnimationPlayer).get_animation(&"walk"), objZombieSelf, "zombie walk against itself")

	# 2. onto the raw Mixamo FBX
	var nodThunder := ClipExtractor.instantiate("res://player/models/ThunderRock.fbx")
	var nodThunderSkeleton := ClipBaker.find_skeleton(nodThunder)
	var objThunderRig := HumanoidRig.new(nodThunderSkeleton, null, HumanoidRig.metres_per_unit(nodThunderSkeleton, nodThunder))
	print("ThunderRock FBX: %d humanoid bones, %.1f m per unit, leg %.4f units, missing %s" % [
			objThunderRig.dicProfileToBone.size(), objThunderRig.fltMetresPerUnit, objThunderRig.fltLegLength, objThunderRig.missing_core()])
	var nodThunderPlayer := nodThunder.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var strPath := String(nodThunderPlayer.get_node(nodThunderPlayer.root_node).get_path_to(nodThunderSkeleton))
	var resBaked := ClipBaker.bake(resWalk, objThunderRig, strPath)
	_compare(resWalk, resBaked, objThunderRig, "zombie walk on ThunderRock FBX")

	# 3. back out through the x100 armature
	var resLibrary := AnimationLibrary.new()
	resLibrary.add_animation(&"walk_back", resBaked)
	nodThunderPlayer.add_animation_library(&"test", resLibrary)
	dicReport = {}
	var resRound := ClipExtractor.extract(nodThunderPlayer, "test/walk_back", null, dicReport)
	_check(resRound != null, "extract from FBX: %s" % dicReport)
	if resRound:
		_check(absf(resRound.fltLegLength - objThunderRig.fltLegLength * objThunderRig.fltMetresPerUnit) < 0.001, "round trip leg length in metres")
		print("round trip: leg %.3f m (zombie %.3f m), speed %.2f m/s" % [resRound.fltLegLength, resWalk.fltLegLength, resRound.fltMoveSpeed])
		var objZombieRig := HumanoidRig.new(ClipBaker.find_skeleton(nodZombie))
		_compare(resRound, ClipBaker.bake(resRound, objZombieRig, "x"), objZombieRig, "round trip back onto the zombie")

	# 4. the player scene (baked metre rig, turned model)
	var nodPlayerScene := ClipExtractor.instantiate("res://player/player.tscn")
	# keep the project's own library file untouched: assign into a fresh one in user://
	(ClipBaker.find_player(nodPlayerScene)).remove_animation_library(ClipBaker.LIBRARY_NAME)
	dicReport = {}
	var resPlayerWalk := resWalk.duplicate() as HumanoidClip
	resPlayerWalk.strClipName = "zombie_walk_test"
	resPlayerWalk.strType = "walk"
	resPlayerWalk.apply_type_defaults()
	var strLibraryPath := "user://anim_retarget_test.tres"
	var bolOk := ClipBaker.assign(nodPlayerScene, [resPlayerWalk], null, strLibraryPath, dicReport)
	_check(bolOk, "assign to player.tscn: %s" % dicReport)
	if bolOk:
		var nodAnimPlayer := ClipBaker.find_player(nodPlayerScene)
		var resPlayerAnim := nodAnimPlayer.get_animation(&"tagged/zombie_walk_test")
		var objPlayerRig := HumanoidRig.new(ClipBaker.find_skeleton(nodPlayerScene))
		_compare(resWalk, resPlayerAnim, objPlayerRig, "zombie walk on player.tscn")
		print("player walk speed meta %.2f m/s, track 0 %s" % [resPlayerAnim.get_meta(&"move_speed"), resPlayerAnim.track_get_path(0)])
		print("assigned: ", ClipBaker.list_assigned(nodPlayerScene).filter(func(dicA: Dictionary) -> bool: return dicA.type != "untagged"))
	nodPlayerScene.free()
	nodThunder.free()
	nodZombie.free()
	print("FAILED: %d" % _intFailures if _intFailures > 0 else "all retarget checks passed")
	quit(1 if _intFailures > 0 else 0)


func _check(bolOk: bool, strWhat: String) -> void:
	if not bolOk:
		_intFailures += 1
		print("FAIL ", strWhat)


## Play resAnimation on objRig's skeleton and compare each humanoid bone's
## direction with the clip's, in the canonical frame. Also checks the hips
## height (relative to leg length) and that the feet reach the ground.
func _compare(resClip: HumanoidClip, resAnimation: Animation, objRig: HumanoidRig, strWhat: String) -> void:
	var nodSkeleton := objRig.nodSkeleton
	var dicTrackByBone := {}
	var intHipsTrack := -1
	for intTrack in resAnimation.get_track_count():
		var intBone := nodSkeleton.find_bone(resAnimation.track_get_path(intTrack).get_concatenated_subnames())
		if resAnimation.track_get_type(intTrack) == Animation.TYPE_ROTATION_3D:
			dicTrackByBone[intBone] = intTrack
		elif resAnimation.track_get_type(intTrack) == Animation.TYPE_POSITION_3D:
			intHipsTrack = intTrack
	var trnToCanonical := objRig.trnCanonical.inverse()
	var fltWorst := 0.0
	var strWorst := ""
	var fltHipsWorst := 0.0
	var fltLowestFoot := INF
	var fltRestFoot := objRig.vc3RestArray[objRig.bone(&"LeftFoot")].y
	for intFrame in resClip.intFrames:
		var fltTime := minf(intFrame / resClip.fltFps, resClip.fltLength)
		for intBone in nodSkeleton.get_bone_count():
			nodSkeleton.set_bone_pose(intBone, nodSkeleton.get_bone_rest(intBone))
		for intBone in dicTrackByBone:
			nodSkeleton.set_bone_pose_rotation(intBone, resAnimation.rotation_track_interpolate(dicTrackByBone[intBone], fltTime))
		var intHips := objRig.bone(&"Hips")
		nodSkeleton.set_bone_pose_position(intHips, resAnimation.position_track_interpolate(intHipsTrack, fltTime))
		for strProfile in objRig.dicProfileToBone:
			if not resClip.dicRotationTracks.has(strProfile):
				continue
			var strChild := HumanoidRig.main_child(strProfile, objRig.dicProfileToBone, resClip.dicRestPositions)
			if strChild == &"":
				continue
			var vc3Target := trnToCanonical * (_global_pose(nodSkeleton, objRig.bone(strChild)).origin - _global_pose(nodSkeleton, objRig.bone(strProfile)).origin)
			var vc3RestDir: Vector3 = ((resClip.dicRestPositions[strChild] as Vector3) - (resClip.dicRestPositions[strProfile] as Vector3)).normalized()
			var trnTurn := Basis(resClip.rotation_at(strProfile, intFrame)) * Basis(resClip.dicRestRotations[strProfile] as Quaternion).inverse()
			var fltError := rad_to_deg(vc3Target.normalized().angle_to(trnTurn * vc3RestDir))
			if fltError > fltWorst:
				fltWorst = fltError
				strWorst = "%s frame %d" % [strProfile, intFrame]
		var vc3Hips := trnToCanonical * _global_pose(nodSkeleton, intHips).origin
		var vc3HipsRest := objRig.vc3RestArray[intHips]
		var fltSourceRise: float = (resClip.vc3HipsArray[intFrame].y - (resClip.dicRestPositions[&"Hips"] as Vector3).y) / resClip.fltLegLength
		fltHipsWorst = maxf(fltHipsWorst, absf((vc3Hips.y - vc3HipsRest.y) / objRig.fltLegLength - fltSourceRise))
		for strFoot in [&"LeftFoot", &"RightFoot"]:
			fltLowestFoot = minf(fltLowestFoot, (trnToCanonical * _global_pose(nodSkeleton, objRig.bone(strFoot)).origin).y)
	var fltFootGap := (fltLowestFoot - fltRestFoot) / objRig.fltLegLength
	print("%s: worst bone %.2f deg (%s), hips height off by %.3f legs, lowest foot %.3f legs from rest height" % [
			strWhat, fltWorst, strWorst, fltHipsWorst, fltFootGap])
	_check(fltWorst <= MAX_ERROR_DEG, strWhat + " bone directions")
	_check(fltHipsWorst < 0.01, strWhat + " hips height")
	_check(absf(fltFootGap) < 0.12, strWhat + " feet reach the ground")


## A bone's pose in skeleton space, worked out from the local poses (the
## skeleton's own cache only updates inside a running scene tree).
static func _global_pose(nodSkeleton: Skeleton3D, intBone: int) -> Transform3D:
	var trnOut := nodSkeleton.get_bone_pose(intBone)
	var intParent := nodSkeleton.get_bone_parent(intBone)
	while intParent != -1:
		trnOut = nodSkeleton.get_bone_pose(intParent) * trnOut
		intParent = nodSkeleton.get_bone_parent(intParent)
	return trnOut
