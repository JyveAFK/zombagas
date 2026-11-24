extends SceneTree
## Plays the real main scene with a scripted fight and saves screenshots
## (needs a display; in a container use xvfb-run with gl_compatibility):
##
##   xvfb-run godot --fixed-fps 30 --path . --rendering-method gl_compatibility -s res://tests/combat_shots.gd -- <out_dir>
##
## The player is moved to an open spot, the horde is drawn in, then: a few
## quick swings, a full charge, the heavy swing and a barge. Shots are taken
## at the frames in SHOTS.

const START := Vector3(-20.0, 0.2, 20.0)
const GATHER := 330
## [frame after GATHER, held?]
const SCRIPT := [[0, true], [3, false], [10, true], [13, false], [40, true], [80, false], [90, true], [93, false]]
const SHOTS := {-1: "00_gathered", 5: "01_light", 60: "02_charging", 84: "03_heavy_hit", 95: "04_barge", 115: "05_aftermath", 150: "06_down"}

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
	var nodPlayer: Player = _nodMain.nodPlayer
	if _intFrame == 2:
		nodPlayer.global_position = START
		nodPlayer.reset_physics_interpolation()
		nodPlayer.bolTestInput = true
		nodPlayer.bolInvulnerable = true  # screenshots of the swings, not of dying
		_nodMain.nodHorde.fltAggroRadius = 60.0
		_nodMain.nodHud.visible = false
	var intT := _intFrame - GATHER
	for objStep in SCRIPT:
		if objStep[0] == intT:
			nodPlayer.bolTestAttackHeld = objStep[1]
	if SHOTS.has(intT):
		var strPath: String = _strDir.path_join("%s.png" % SHOTS[intT])
		root.get_texture().get_image().save_png(strPath)
		print("saved ", strPath, "  ", _nodMain.nodHorde.dicStats)
	return intT > 150
