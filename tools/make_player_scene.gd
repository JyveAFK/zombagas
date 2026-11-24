extends SceneTree
## Regenerates player/player.tscn (collision, model instance, bat and camera
## rig). Only needed if the scene is lost; normally edit it in the editor.
## The model itself is player/player_model.tscn (tools/import_player_cli.gd).
##
##   godot --headless --path . -s res://tools/make_player_scene.gd

## Sized for ThunderRock (about 2.1 m tall). Camera pivots at head height, sits off the right shoulder, and stays close.
const PIVOT_HEIGHT := 1.85
const SHOULDER_OFFSET := Vector3(0.65, 0.1, 0.0)
const CAMERA_DISTANCE := 2.6


func _initialize() -> void:
	var nodPlayer := CharacterBody3D.new()
	nodPlayer.name = "Player"
	nodPlayer.set_script(load("res://scripts/player.gd"))

	var resShape := CapsuleShape3D.new()
	resShape.radius = 0.4
	resShape.height = 2.0
	var nodCollision := CollisionShape3D.new()
	nodCollision.name = "CollisionShape3D"
	nodCollision.shape = resShape
	nodCollision.position.y = 1.0
	_add(nodPlayer, nodCollision, nodPlayer)

	var nodVisual := Node3D.new()
	nodVisual.name = "Visual"
	_add(nodPlayer, nodVisual, nodPlayer)
	var nodModel := (load("res://player/player_model.tscn") as PackedScene).instantiate()
	_add(nodVisual, nodModel, nodPlayer)
	# the weapon rides the right hand: RightHand (BoneAttachment3D) > WeaponSocket > Bat
	var nodSkeleton := nodModel.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var nodSocket := Player.make_weapon_socket(nodSkeleton, PlayerPose.new(nodSkeleton).bone("hand_r"))
	nodSocket.get_parent().owner = nodPlayer
	nodSocket.owner = nodPlayer
	var nodBat := (load(Player.BAT_SCENE) as PackedScene).instantiate()
	nodSocket.add_child(nodBat)
	nodBat.owner = nodPlayer

	var nodYaw := Node3D.new()
	nodYaw.name = "CameraYaw"
	nodYaw.position.y = PIVOT_HEIGHT
	_add(nodPlayer, nodYaw, nodPlayer)
	var nodPitch := Node3D.new()
	nodPitch.name = "CameraPitch"
	nodPitch.rotation.x = -0.2
	_add(nodYaw, nodPitch, nodPlayer)
	var nodArm := SpringArm3D.new()
	nodArm.name = "SpringArm3D"
	nodArm.position = SHOULDER_OFFSET
	nodArm.spring_length = CAMERA_DISTANCE
	nodArm.margin = 0.2
	var resProbe := SphereShape3D.new()
	resProbe.radius = 0.2
	nodArm.shape = resProbe
	_add(nodPitch, nodArm, nodPlayer)
	var nodCamera := Camera3D.new()
	nodCamera.name = "Camera3D"
	nodCamera.fov = 70.0
	nodCamera.near = 0.05
	nodCamera.far = 600.0
	_add(nodArm, nodCamera, nodPlayer)

	var resPacked := PackedScene.new()
	var intError := resPacked.pack(nodPlayer)
	if intError == OK:
		intError = ResourceSaver.save(resPacked, "res://player/player.tscn")
	print("saved player.tscn: ", error_string(intError))
	nodPlayer.free()
	quit()


func _add(nodParent: Node, nodChild: Node, nodOwner: Node) -> void:
	nodParent.add_child(nodChild)
	nodChild.owner = nodOwner
