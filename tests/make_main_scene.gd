extends SceneTree
## Regenerates scenes/main.tscn with its setup nodes (WorldEnvironment, Sun).
## Only needed if the scene is lost; normally edit main.tscn in the editor.
##
##   godot --headless --path . -s res://tests/make_main_scene.gd


func _initialize() -> void:
	var nodRoot := Node3D.new()
	nodRoot.name = "Main"
	nodRoot.set_script(load("res://scripts/main.gd"))
	for nodChild in [SceneDefaults.make_world_environment(), SceneDefaults.make_sun()]:
		nodRoot.add_child(nodChild)
		nodChild.owner = nodRoot
	var resPacked := PackedScene.new()
	var intError := resPacked.pack(nodRoot)
	if intError == OK:
		intError = ResourceSaver.save(resPacked, "res://scenes/main.tscn")
	print("saved main.tscn: ", error_string(intError))
	nodRoot.free()
	quit()
