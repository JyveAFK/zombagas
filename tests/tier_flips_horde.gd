extends SceneTree
## Headless check for zombies flipping between 3D and billboard.
##
##   godot --headless --path . -s res://tests/tier_flips_horde.gd [-- --walk]
##
## Every zombie chases a player standing still (or, with --walk, walking a
## slow circle). After the crowd has formed it counts how often a zombie is
## given a 3D body; in a settled crowd that should be close to zero, since
## the same zombies stay closest.

const COUNT := 1500
const DT := 1.0 / 60.0
const WARMUP := 1800
const MEASURE := 1200

var _nodPlayer: Node3D
var _nodHorde: Horde
var _intStep := 0
var _intEntriesAtStart := 0
var _bolWalk := OS.get_cmdline_user_args().has("--walk")


func _initialize() -> void:
	_nodPlayer = Node3D.new()
	root.add_child(_nodPlayer)
	var nodCamera := Camera3D.new()
	_nodPlayer.add_child(nodCamera)
	nodCamera.position = Vector3(0.55, 1.7, 2.3)
	_nodHorde = Horde.new()
	_nodHorde.fltArenaHalf = 80.0
	_nodHorde.nodPlayer = _nodPlayer
	_nodHorde.nodCamera = nodCamera
	_nodHorde.intInitialCount = COUNT
	_nodHorde.fltAggroRadius = 500.0
	root.add_child(_nodHorde)
	_nodHorde.set_process(false)


func _process(_fltDelta: float) -> bool:
	if _bolWalk:
		var fltTime := _intStep * DT
		_nodPlayer.position = Vector3(cos(fltTime * 0.1) * 12.0, 0.0, sin(fltTime * 0.1) * 12.0)
	_nodHorde.step(DT)
	_nodHorde.objFlow.finish()
	_intStep += 1
	if _intStep == WARMUP:
		_intEntriesAtStart = _nodHorde.dicStats.near_entries
	if _intStep == WARMUP + MEASURE:
		var fltSeconds := MEASURE * DT
		print("tier flips (%s): %.1f zombies given a 3D body per second | 3D now %d" % [
			"walking" if _bolWalk else "standing",
			(_nodHorde.dicStats.near_entries - _intEntriesAtStart) / fltSeconds, _nodHorde.dicStats.near])
		_nodHorde.free()
		return true
	return false
