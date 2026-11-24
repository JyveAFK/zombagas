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

	# delete from the library
	_check(ClipExtractor.delete_clip(resWalk) == "", "delete")
	_check(not FileAccess.file_exists(strDir.path_join("zombie_shuffle.tres")), "deleted file gone")
	_check(ClipExtractor.saved_clips().size() == 1, "one clip left")

	nodPlayerScene.free()
	nodZombie.free()
	print("FAILED: %d" % _intFailures if _intFailures > 0 else "all manage checks passed")
	quit(1 if _intFailures > 0 else 0)


func _check(bolOk: bool, strWhat: String) -> void:
	if not bolOk:
		_intFailures += 1
		print("FAIL ", strWhat)
