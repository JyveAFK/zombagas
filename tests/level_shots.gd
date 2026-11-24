extends SceneTree
## Screenshots of the level HUD (needs a display; in a container use xvfb-run):
##
##   xvfb-run godot --fixed-fps 30 --path . --rendering-method gl_compatibility -s res://tests/level_shots.gd -- <out_dir>
##
## 01_start: the HUD at the start, a pickup in view. 02_hurt: swarmed at low
## health (red edges). 03_dead: the death screen. 04_won: the win screen.

var _nodMain: Node3D
var _intFrame := 0
var _strDir := "."


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strDir = strArgArray[0]
	_nodMain = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_nodMain)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	var nodPlayer: Player = _nodMain.get("nodPlayer")
	var nodHud: GameHud = _nodMain.get("nodGameHud")
	var nodHorde: Horde = _nodMain.get("nodHorde")
	if _intFrame == 2:
		(_nodMain.get("nodHud") as Label).visible = false
		nodPlayer.bolTestInput = true
		# face the first pickup
		(nodPlayer.get_node("CameraYaw") as Node3D).rotation.y = 0.25
	if _intFrame == 40:
		_shot("01_start")
		nodPlayer.take_damage(nodPlayer.fltMaxHealth * 0.78)
		nodHorde.fltAggroRadius = 500.0
		nodHorde.set_count(900)
		nodPlayer.fltGrabDamage = 0.6
	if _intFrame > 40 and nodPlayer.intGrabbers >= 2 and _intFrame < 2000 and not has_meta("hurt"):
		set_meta("hurt", true)
		set_meta("hurt_frame", _intFrame + 20)
	if has_meta("hurt_frame") and _intFrame == int(get_meta("hurt_frame")):
		_shot("02_hurt")
		nodPlayer.fltGrabDamage = 30.0
	if nodPlayer.bolDead and not has_meta("dead"):
		set_meta("dead", _intFrame + 45)
	if has_meta("dead") and _intFrame == int(get_meta("dead")):
		_shot("03_dead")
		# fake the win screen on top for its picture
		nodHud.intState = GameHud.STATE_PLAYING
		nodHud.call("_on_reached")
	if has_meta("dead") and _intFrame == int(get_meta("dead")) + 5:
		_shot("04_won")
		quit()
		return true
	if _intFrame > 3000:
		quit(1)
		return true
	return false


func _shot(strName: String) -> void:
	var resImage := root.get_texture().get_image()
	resImage.save_png(_strDir.path_join(strName + ".png"))
	print("saved ", strName)
