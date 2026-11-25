extends SceneTree
## Renders 3D zombies through their attack loop side by side, for checking
## the swipes by eye (needs a display; in a container use xvfb-run):
##
##   xvfb-run godot --path . --rendering-method gl_compatibility -s res://tests/zombie_attack_sheet.gd -- out.png [side] [boss]
##
## Top row: reach, then the attack at 0, 0.21, 0.3, 0.4 (left swipe: wound
## up, raking, recovering). Bottom row: the right swipe at 0.5 .. 0.9.
## "boss" draws the first boss model (or a normal zombie at boss size).

const STEPS := [-1.0, 0.0, 0.21, 0.3, 0.4, 0.5, 0.71, 0.8, 0.9, 0.97]

var _intFrame := 0
var _nodZombieArray: Array[Zombie] = []
var _strOut := "zombie_attack_sheet.png"
var _resRoster: ZombieRoster
var _fltScale := 1.0


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strOut = strArgArray[0]
	var bolSide := strArgArray.has("side")
	var bolBoss := strArgArray.has("boss")
	var nodWorld := Node3D.new()
	root.add_child(nodWorld)
	var nodEnvironment := SceneDefaults.make_world_environment()
	nodEnvironment.environment.fog_enabled = false
	nodWorld.add_child(nodEnvironment)
	nodWorld.add_child(SceneDefaults.make_sun())
	var resScene := load("res://zombies/zombie.tscn") as PackedScene
	var resRoster := load("res://zombies/zombie_roster.tres") as ZombieRoster
	var resBossRoster := load("res://zombies/boss_roster.tres") as ZombieRoster
	var fltScale := 1.0
	if bolBoss:
		if resBossRoster and resBossRoster.appearance_count() > 0:
			resRoster = resBossRoster
		else:
			fltScale = 1.6
	_resRoster = resRoster
	_fltScale = fltScale
	var fltSpacing := 1.7 * fltScale
	for intStep in STEPS.size():
		var nodZombie := resScene.instantiate() as Zombie
		var vc3Spot := Vector3((intStep % 5) * fltSpacing - 2.0 * fltSpacing, -2.3 * fltScale * floorf(intStep / 5.0), 0)
		nodZombie.position = vc3Spot
		# zombies face -Z: turn them to face the camera (+Z), or show the right side
		nodZombie.rotation.y = PI + (-PI * 0.5 if bolSide else 0.0)
		nodWorld.add_child(nodZombie)
		_nodZombieArray.append(nodZombie)
		var nodLabel := Label3D.new()
		var fltStep: float = STEPS[intStep]
		nodLabel.text = "reach" if fltStep < 0.0 else "attack %.2f" % fltStep
		nodLabel.position = vc3Spot + Vector3(0, 2.0 * fltScale, 0)
		nodLabel.font_size = 24
		nodWorld.add_child(nodLabel)
	var nodCamera := Camera3D.new()
	nodCamera.projection = Camera3D.PROJECTION_ORTHOGONAL
	nodCamera.size = 5.2 * fltScale
	nodCamera.position = Vector3(0, -0.2 * fltScale, 10)
	nodWorld.add_child(nodCamera)
	nodCamera.make_current()


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	if _intFrame == 1:
		# looks go on once the zombies are ready (their @onready nodes are set)
		for nodZombie in _nodZombieArray:
			nodZombie.set_appearance(_resRoster, 0)
			nodZombie.set_tint_seed(0.3)
			nodZombie.set_body_scale(_fltScale)
	for intStep in _nodZombieArray.size():
		var fltStep: float = STEPS[intStep]
		if fltStep < 0.0:
			_nodZombieArray[intStep].set_reaction(Zombie.REACT_REACH, 0.0, 0.0)
		else:
			_nodZombieArray[intStep].set_reaction(Zombie.REACT_ATTACK, fltStep, 0.0)
	if _intFrame == 5:
		root.get_texture().get_image().save_png(_strOut)
		print("saved ", _strOut)
		return true
	return false
