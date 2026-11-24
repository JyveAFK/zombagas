extends SceneTree
## Renders the player's procedural poses side by side, for checking them by
## eye (needs a display; in a container use xvfb-run):
##
##   xvfb-run godot --path . --rendering-method gl_compatibility -s res://tests/pose_sheet.gd -- out.png [side]

const POSE_TABLE := {
	"CARRY": PlayerPose.CARRY, "LIGHT_WINDUP": PlayerPose.LIGHT_WINDUP, "LIGHT_CONTACT": PlayerPose.LIGHT_CONTACT,
	"LIGHT_FOLLOW": PlayerPose.LIGHT_FOLLOW, "BACK_CONTACT": PlayerPose.BACK_CONTACT, "HEAVY_WINDUP": PlayerPose.HEAVY_WINDUP,
	"HEAVY_CONTACT": PlayerPose.HEAVY_CONTACT, "HEAVY_FOLLOW": PlayerPose.HEAVY_FOLLOW, "BARGE": PlayerPose.BARGE, "RUN": PlayerPose.CARRY,
}
const POSES := ["CARRY", "LIGHT_WINDUP", "LIGHT_CONTACT", "LIGHT_FOLLOW", "BACK_CONTACT", "HEAVY_WINDUP", "HEAVY_CONTACT", "HEAVY_FOLLOW", "BARGE", "RUN"]

var _intFrame := 0
## [PlayerPose, upper pose, run amount, bat, hand bone] per model. Posed
## every frame: a pose set before the first frame can be reset to the rest
## pose when the skeleton first updates.
var _objModelArray := []
var _strOut := "pose_sheet.png"


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strOut = strArgArray[0]
	var bolSide := strArgArray.has("side")
	var nodWorld := Node3D.new()
	root.add_child(nodWorld)
	var nodEnvironment := SceneDefaults.make_world_environment()
	nodEnvironment.environment.fog_enabled = false
	nodWorld.add_child(nodEnvironment)
	nodWorld.add_child(SceneDefaults.make_sun())
	var resModel := load("res://player/player_model.tscn") as PackedScene
	for intPose in POSES.size():
		var nodHolder := Node3D.new()
		var vc3Spot := Vector3((intPose % 5) * 1.6 - 3.2, -2.6 * floorf(intPose / 5.0), 0)
		nodHolder.position = vc3Spot
		# face the camera (+Z) from the front, or show the right side
		nodHolder.rotation.y = PI + (PI * 0.5 if bolSide else 0.0)
		nodWorld.add_child(nodHolder)
		var nodModel := resModel.instantiate() as Node3D
		nodHolder.add_child(nodModel)
		var nodSkeleton := nodModel.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var objPose := PlayerPose.new(nodSkeleton)
		var strPose: String = POSES[intPose]
		var dicUpper: Dictionary = POSE_TABLE[strPose]
		var nodSocket := Player.make_weapon_socket(nodSkeleton, objPose.bone("hand_r"))
		nodSocket.add_child(load(Player.BAT_SCENE).instantiate())
		_objModelArray.append([objPose, dicUpper, 1.0 if strPose == "RUN" else 0.0, nodSocket])
		var nodLabel := Label3D.new()
		nodLabel.text = strPose
		nodLabel.position = vc3Spot + Vector3(0, 2.05, 0)
		nodLabel.font_size = 24
		nodWorld.add_child(nodLabel)
	var nodCamera := Camera3D.new()
	nodCamera.projection = Camera3D.PROJECTION_ORTHOGONAL
	nodCamera.size = 5.6
	nodCamera.position = Vector3(0, -0.1, 10)
	nodWorld.add_child(nodCamera)
	nodCamera.make_current()


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	for objModel in _objModelArray:
		var objPose: PlayerPose = objModel[0]
		objPose.apply(objModel[1], 0.25, objModel[2], 1.0)
		Player.aim_weapon(objPose.nodSkeleton, objPose.bone("hand_r"), objModel[3], objPose.vc3BatDir, 1.0)
	if _intFrame == 5:
		root.get_texture().get_image().save_png(_strOut)
		print("saved ", _strOut)
		return true
	return false
