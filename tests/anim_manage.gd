extends SceneTree
## Checks the Animation Manager's rename, delete and remove-from-rig, using
## a clips folder in user:// so the project's files aren't touched:
##   godot --headless --path . -s res://tests/anim_manage.gd

var _intFailures := 0


func _init() -> void:
	var strDir := "user://anim_manage_test_clips"
	DirAccess.make_dir_recursive_absolute(strDir)
	for strFile in DirAccess.get_files_at(strDir):
		DirAccess.remove_absolute(strDir.path_join(strFile))
	ProjectSettings.set_setting(AnimationManagerSettings.KEY_CLIPS_DIR, strDir)

	var nodZombie := ClipExtractor.instantiate("res://zombies/zombie.tscn")
	var nodPlayer := ClipExtractor.list_animations(nodZombie)[0].player as AnimationPlayer
	var dicReport := {}
	var strPath := ClipExtractor.extract_to_file(nodPlayer, "walk", "walk", "walk", "res://zombies/zombie.tscn", null, dicReport)
	ClipExtractor.extract_to_file(nodPlayer, "idle", "idle", "idle", "res://zombies/zombie.tscn", null, {})
	_check(strPath == strDir.path_join("walk.tres"), "extract to %s (%s)" % [strPath, dicReport])
	var resWalk := load(strPath) as HumanoidClip

	# rename: the file moves with it, and names can't clash
	_check(ClipExtractor.rename_clip(resWalk, "zombie shuffle") == "", "rename")
	_check(not FileAccess.file_exists(strDir.path_join("walk.tres")), "old file gone after rename")
	_check(FileAccess.file_exists(strDir.path_join("zombie_shuffle.tres")), "new file there after rename")
	_check(resWalk.strClipName == "zombie_shuffle" and resWalk.resource_path == strDir.path_join("zombie_shuffle.tres"), "clip renamed in memory")
	var resReloaded := ResourceLoader.load(strDir.path_join("zombie_shuffle.tres"), "", ResourceLoader.CACHE_MODE_IGNORE) as HumanoidClip
	_check(resReloaded != null and resReloaded.strClipName == "zombie_shuffle" and resReloaded.intFrames == resWalk.intFrames, "renamed file loads")
	_check(ClipExtractor.rename_clip(resWalk, "idle") != "", "rename onto an existing clip is refused")
	_check(ClipExtractor.saved_clips().map(func(resA: HumanoidClip) -> String: return resA.strClipName) == ["idle", "zombie_shuffle"], "clip list after rename")

	# assign both to the player (into a user:// library), then remove one
	var nodPlayerScene := ClipExtractor.instantiate("res://player/player.tscn")
	ClipBaker.find_player(nodPlayerScene).remove_animation_library(ClipBaker.LIBRARY_NAME)
	var resClipArray: Array = ClipExtractor.saved_clips()
	_check(ClipBaker.assign(nodPlayerScene, resClipArray, null, "user://anim_manage_test_library.tres", {}), "assign")
	var strSkippedArray := PackedStringArray()
	var strRemovedArray := ClipBaker.remove_assigned(nodPlayerScene, ["tagged/idle", "tagged/nope"], strSkippedArray)
	_check(strRemovedArray == PackedStringArray(["tagged/idle"]) and strSkippedArray == PackedStringArray(["tagged/nope"]), "remove from rig: %s, skipped %s" % [strRemovedArray, strSkippedArray])
	var resLibrary := ResourceLoader.load("user://anim_manage_test_library.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as AnimationLibrary
	_check(resLibrary != null and not resLibrary.has_animation(&"idle") and resLibrary.has_animation(&"zombie_shuffle"), "library file saved without the removed clip")

	# bake options: each trim keeps the motion (within its errors)
	var nodSkeleton := ClipBaker.find_skeleton(nodPlayerScene)
	var objRig := HumanoidRig.new(nodSkeleton, null, HumanoidRig.metres_per_unit(nodSkeleton, nodPlayerScene))
	var resFull := ClipBaker.bake(resWalk, objRig, "Skeleton")
	var dicNone := {"optimize": false, "remove_immutable": false, "compress": false}
	_check(ClipBaker.trim(resFull.duplicate(true) as Animation, nodSkeleton, dicNone, resWalk.fltFps) == 0, "no options: nothing removed")
	var resImmutable := resFull.duplicate(true) as Animation
	var intRemoved := ClipBaker.trim(resImmutable, nodSkeleton, {"remove_immutable": true}, resWalk.fltFps)
	_check(resImmutable.get_track_count() == resFull.get_track_count() - intRemoved, "remove immutable: %d of %d tracks removed" % [intRemoved, resFull.get_track_count()])
	var dicBoth := {"optimize": true, "velocity_error": 0.01, "angular_error": 0.01, "precision_error": 3, "remove_immutable": true}
	var resOptimized := resFull.duplicate(true) as Animation
	ClipBaker.trim(resOptimized, nodSkeleton, dicBoth, resWalk.fltFps)
	_check(_key_count(resOptimized) < _key_count(resFull), "optimize: %d keys from %d" % [_key_count(resOptimized), _key_count(resFull)])
	_check(_worst_angle(resFull, resOptimized, nodSkeleton) < 2.0, "optimize keeps the pose: %.2f deg worst" % _worst_angle(resFull, resOptimized, nodSkeleton))
	var resCompressed := resFull.duplicate(true) as Animation
	dicBoth.compress = true
	dicBoth.page_size = 8
	ClipBaker.trim(resCompressed, nodSkeleton, dicBoth, resWalk.fltFps)
	_check(_worst_angle(resFull, resCompressed, nodSkeleton) < 3.0, "compress keeps the pose: %.2f deg worst" % _worst_angle(resFull, resCompressed, nodSkeleton))
	_check(resCompressed.get_meta(&"clip_type", "") == "walk" and is_equal_approx(resCompressed.length, resFull.length), "compress keeps tags and length")

	# delete from the library
	_check(ClipExtractor.delete_clip(resWalk) == "", "delete")
	_check(not FileAccess.file_exists(strDir.path_join("zombie_shuffle.tres")), "deleted file gone")
	_check(ClipExtractor.saved_clips().size() == 1, "one clip left")

	nodPlayerScene.free()
	nodZombie.free()
	print("FAILED: %d" % _intFailures if _intFailures > 0 else "all manage checks passed")
	quit(1 if _intFailures > 0 else 0)


func _key_count(resAnimation: Animation) -> int:
	var intCount := 0
	for intTrack in resAnimation.get_track_count():
		intCount += resAnimation.track_get_key_count(intTrack)
	return intCount


## Worst bone rotation difference (degrees) between two bakes, sampled at
## 60 fps. A bone with no track in resTrimmed must be at rest in resFull.
func _worst_angle(resFull: Animation, resTrimmed: Animation, nodSkeleton: Skeleton3D) -> float:
	var fltWorst := 0.0
	for intTrack in resFull.get_track_count():
		if resFull.track_get_type(intTrack) != Animation.TYPE_ROTATION_3D:
			continue
		var objPath := resFull.track_get_path(intTrack)
		var intOther := resTrimmed.find_track(objPath, Animation.TYPE_ROTATION_3D)
		var objRest := nodSkeleton.get_bone_rest(nodSkeleton.find_bone(String(objPath.get_concatenated_subnames()))).basis.orthonormalized().get_rotation_quaternion()
		var fltTime := 0.0
		while fltTime <= resFull.length:
			var objA := resFull.rotation_track_interpolate(intTrack, fltTime)
			var objB := resTrimmed.rotation_track_interpolate(intOther, fltTime) if intOther != -1 else objRest
			fltWorst = maxf(fltWorst, rad_to_deg(objA.angle_to(objB)))
			fltTime += 1.0 / 60.0
	return fltWorst


func _check(bolOk: bool, strWhat: String) -> void:
	if not bolOk:
		_intFailures += 1
		print("FAIL ", strWhat)
