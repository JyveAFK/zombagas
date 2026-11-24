extends SceneTree
## Gives the player clips (the zombie's walk, idle and reach, retargeted
## with the Animation Manager code) and saves side-on screenshots of it
## standing, walking, sprinting and swinging with the reach as an attack
## clip. Needs a display; in a container:
##
##   xvfb-run godot --fixed-fps 30 --path . --rendering-method gl_compatibility -s res://tests/player_clips_shots.gd -- <out_dir> [front]
##
## "front" films it from the front three-quarter instead of its right side.
##
## Nothing is saved into the project: the clips go into a library in user://.

const SHOTS := {20: "clips_idle", 75: "clips_walk", 82: "clips_walk_2", 140: "clips_sprint", 175: "clips_attack", 179: "clips_attack_2"}

var _nodPlayer: Player
var _nodCamera: Camera3D
var _intFrame := 0
var _strDir := "."
var _vc3CameraOffset := Vector3(3.6, 1.2, 0.0)


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strDir = strArgArray[0]
	if strArgArray.size() > 1 and strArgArray[1] == "front":
		_vc3CameraOffset = Vector3(2.0, 1.2, -3.0)
	var nodZombie := ClipExtractor.instantiate("res://zombies/zombie.tscn")
	var nodZombiePlayer := ClipExtractor.list_animations(nodZombie)[0].player as AnimationPlayer
	var resClipArray: Array = []
	for strPair in [["walk", "walk"], ["idle", "idle"], ["reach", "attack"]]:
		var resClip := ClipExtractor.extract(nodZombiePlayer, strPair[0], null, {})
		resClip.strClipName = "test_" + strPair[0]
		resClip.strType = strPair[1]
		resClip.apply_type_defaults()
		resClipArray.append(resClip)
	nodZombie.free()

	for strAction in ["move_forward", "move_back", "move_left", "move_right", "sprint", "attack"]:
		if not InputMap.has_action(strAction):
			InputMap.add_action(strAction)
	var nodWorld := Node3D.new()
	root.add_child(nodWorld)
	var nodEnv := WorldEnvironment.new()
	nodEnv.environment = Environment.new()
	nodEnv.environment.background_mode = Environment.BG_COLOR
	nodEnv.environment.background_color = Color(0.45, 0.5, 0.58)
	nodEnv.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	nodEnv.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	nodWorld.add_child(nodEnv)
	var nodSun := DirectionalLight3D.new()
	nodSun.rotation = Vector3(-0.9, 0.6, 0.0)
	nodWorld.add_child(nodSun)
	var nodGround := StaticBody3D.new()
	var nodShape := CollisionShape3D.new()
	nodShape.shape = BoxShape3D.new()
	(nodShape.shape as BoxShape3D).size = Vector3(200, 1, 200)
	nodShape.position.y = -0.5
	nodGround.add_child(nodShape)
	var nodFloor := MeshInstance3D.new()
	nodFloor.mesh = PlaneMesh.new()
	(nodFloor.mesh as PlaneMesh).size = Vector2(200, 200)
	nodGround.add_child(nodFloor)
	nodWorld.add_child(nodGround)

	_nodPlayer = (load("res://player/player.tscn") as PackedScene).instantiate() as Player
	var nodAnim := _nodPlayer.get_node("Animations") as AnimationPlayer
	nodAnim.remove_animation_library(&"tagged")  # keep the project's library file untouched
	var dicReport := {}
	ClipBaker.assign(_nodPlayer, resClipArray, null, "user://player_clips_test.tres", dicReport)
	print("assigned: ", dicReport)
	_nodPlayer.bolTestInput = true
	nodWorld.add_child(_nodPlayer)
	_nodCamera = Camera3D.new()
	nodWorld.add_child(_nodCamera)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	# view following the player (side-on by default)
	_nodCamera.global_position = _nodPlayer.global_position + _vc3CameraOffset
	_nodCamera.look_at(_nodPlayer.global_position + Vector3(0, 0.95, 0))
	_nodCamera.make_current()
	if _intFrame == 40:
		Input.action_press("move_forward")
	if _intFrame == 100:
		Input.action_press("sprint")
	if _intFrame == 150:
		Input.action_release("sprint")
		Input.action_release("move_forward")
	if _intFrame == 170:
		_nodPlayer.bolTestAttackHeld = true
	if _intFrame == 172:
		_nodPlayer.bolTestAttackHeld = false
	if SHOTS.has(_intFrame):
		var strPath: String = _strDir.path_join("%s.png" % SHOTS[_intFrame])
		root.get_texture().get_image().save_png(strPath)
		print("saved ", strPath, " speed %.2f, swings %d" % [Vector2(_nodPlayer.velocity.x, _nodPlayer.velocity.z).length(), _nodPlayer.intSwings])
	return _intFrame > 185
