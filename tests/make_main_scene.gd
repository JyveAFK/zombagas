extends SceneTree
## Makes sure scenes/main.tscn has all its setup nodes: WorldEnvironment, Sun,
## Level (scripts/test_level.gd, with its Pickups), Player, Horde and GameHud. If the scene exists it is
## loaded and only the missing nodes are added, so edits made in the editor
## are kept; otherwise it is built from scratch.
## Normally just edit main.tscn in the editor.
##
##   godot --headless --path . -s res://tests/make_main_scene.gd

const SCENE_PATH := "res://scenes/main.tscn"


func _initialize() -> void:
	var nodRoot: Node3D
	if ResourceLoader.exists(SCENE_PATH):
		nodRoot = (load(SCENE_PATH) as PackedScene).instantiate() as Node3D
	else:
		nodRoot = Node3D.new()
		nodRoot.name = "Main"
		nodRoot.set_script(load("res://scripts/main.gd"))

	if nodRoot.find_children("*", "WorldEnvironment", true, false).is_empty():
		_add(nodRoot, SceneDefaults.make_world_environment())
	if nodRoot.find_children("*", "DirectionalLight3D", true, false).is_empty():
		_add(nodRoot, SceneDefaults.make_sun())

	var nodLevel := nodRoot.get_node_or_null("Level") as Node3D
	if nodLevel == null:
		nodLevel = TestLevel.build()
		_add(nodRoot, nodLevel)
		TestLevel.set_owner_recursive(nodLevel, nodRoot)

	var nodPlayer := nodRoot.get_node_or_null("Player") as Node3D
	if nodPlayer == null:
		nodPlayer = (load("res://player/player.tscn") as PackedScene).instantiate() as Node3D
		nodPlayer.name = "Player"
		nodPlayer.position = TestLevel.PLAYER_START
		_add(nodRoot, nodPlayer)

	# The Horde reads its links in _ready, so it comes after the Level and
	# the Player.
	var nodHorde := nodRoot.get_node_or_null("Horde") as Horde
	if nodHorde == null:
		nodHorde = Horde.new()
		nodHorde.name = "Horde"
		_add(nodRoot, nodHorde)
	if nodHorde.nodPlayer == null:
		nodHorde.nodPlayer = nodPlayer
	if nodHorde.nodObstacles == null:
		nodHorde.nodObstacles = nodLevel.get_node_or_null("Obstacles") as Node3D
	nodRoot.move_child(nodHorde, -1)

	if nodLevel.get_node_or_null("Pickups") == null:
		var nodPickups := TestLevel.build_pickups()
		nodLevel.add_child(nodPickups)
		nodPickups.owner = nodRoot
		for nodPickup in nodPickups.get_children():
			nodPickup.owner = nodRoot

	var nodHud := nodRoot.get_node_or_null("GameHud") as GameHud
	if nodHud == null:
		nodHud = (load("res://ui/game_hud.tscn") as PackedScene).instantiate() as GameHud
		nodHud.name = "GameHud"
		_add(nodRoot, nodHud)
	if nodHud.nodPlayer == null:
		nodHud.nodPlayer = nodPlayer as Player
	if nodHud.nodHorde == null:
		nodHud.nodHorde = nodHorde
	if nodHud.nodObjective == null:
		nodHud.nodObjective = nodLevel.get_node_or_null("Objective") as Objective

	var resPacked := PackedScene.new()
	var intError := resPacked.pack(nodRoot)
	if intError == OK:
		intError = ResourceSaver.save(resPacked, SCENE_PATH)
	print("saved main.tscn: ", error_string(intError))
	nodRoot.free()
	quit()


func _add(nodRoot: Node, nodChild: Node) -> void:
	nodRoot.add_child(nodChild)
	nodChild.owner = nodRoot
