extends SceneTree
## Regenerates scenes/main.tscn with its setup nodes (WorldEnvironment, Sun).
## Only needed if the scene is lost; normally edit main.tscn in the editor.
##
##   godot --headless --path . -s res://tests/make_main_scene.gd


func _initialize() -> void:
	var root_node := Node3D.new()
	root_node.name = "Main"
	root_node.set_script(load("res://scripts/main.gd"))
	for child in [SceneDefaults.make_world_environment(), SceneDefaults.make_sun()]:
		root_node.add_child(child)
		child.owner = root_node
	var packed := PackedScene.new()
	var err := packed.pack(root_node)
	if err == OK:
		err = ResourceSaver.save(packed, "res://scenes/main.tscn")
	print("saved main.tscn: ", error_string(err))
	root_node.free()
	quit()
