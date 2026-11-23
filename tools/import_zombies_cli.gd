extends SceneTree
## Command-line entry point.
##
##   godot --headless --path . -s res://tools/import_zombies_cli.gd
##       import models as variants and update the roster
##   godot --headless --path . -s res://tools/import_zombies_cli.gd -- --rebuild
##       also regenerate the animation library, zombie.tscn and
##       sprite_baker.tscn from the rig (overwrites edits to those files)


func _initialize() -> void:
	var bolRebuild := "--rebuild" in OS.get_cmdline_user_args()
	print(ZombieImporter.import_models())
	if bolRebuild:
		print(ZombieImporter.build_animations())
		print(ZombieImporter.build_base_scene())
		print(ZombieImporter.build_baker_scene())
	quit()
