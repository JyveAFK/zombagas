extends SceneTree
## Headless benchmark for the horde simulation (no rendering).
##
##   godot --headless --path . -s res://tests/bench_horde.gd
##
## Each scenario runs 20 simulated seconds at 30 steps per second and prints
## the average CPU cost per frame of the sim and the tier pass.
##   circling: the player walks a circle in the middle of the arena
##   swarmed:  the player stands still and every zombie chases, so the whole
##             horde packs in around them (the worst case seen in play)

const SCENARIOS := [
	{"name": "circling", "count": 600, "swarm": false},
	{"name": "circling", "count": 1200, "swarm": false},
	{"name": "circling", "count": 2400, "swarm": false},
	{"name": "swarmed", "count": 2000, "swarm": true, "steps": 2400, "warmup": 2100},
]
const STEPS := 600
const WARMUP := 150
const DT := 1.0 / 30.0

var _nodPlayer: Node3D
var _nodCamera: Camera3D
var _nodHorde: Horde
var _intRun := -1
var _intStep := 0
var _fltSim := 0.0
var _fltTiers := 0.0
var _fltWorst := 0.0


func _initialize() -> void:
	_nodPlayer = Node3D.new()
	root.add_child(_nodPlayer)
	_nodCamera = Camera3D.new()
	_nodPlayer.add_child(_nodCamera)
	_nodCamera.position = Vector3(0.55, 1.7, 2.3)


func _process(_fltDelta: float) -> bool:
	if _nodHorde == null:
		_intRun += 1
		if _intRun >= SCENARIOS.size():
			return true
		_nodHorde = Horde.new()
		_nodHorde.fltArenaHalf = 80.0
		_nodHorde.nodPlayer = _nodPlayer
		_nodHorde.nodCamera = _nodCamera
		_nodHorde.intInitialCount = SCENARIOS[_intRun].count
		if SCENARIOS[_intRun].swarm:
			_nodHorde.fltAggroRadius = 500.0
		root.add_child(_nodHorde)
		_nodHorde.set_process(false)
		_intStep = 0
		_fltSim = 0.0
		_fltTiers = 0.0
		_fltWorst = 0.0
		return false

	var fltTime := _intStep * DT
	if not SCENARIOS[_intRun].swarm:
		_nodPlayer.position = Vector3(cos(fltTime * 0.2) * 15.0, 0.0, sin(fltTime * 0.2) * 15.0)
	else:
		_nodPlayer.position = Vector3.ZERO
	_nodHorde.step(DT)
	_nodHorde.objFlow.finish()  # keep the field fresh; this loop runs faster than real frames
	var dicStats := _nodHorde.dicStats
	if _intStep >= SCENARIOS[_intRun].get("warmup", WARMUP):
		_fltSim += dicStats.sim_ms
		_fltTiers += dicStats.tier_ms
		_fltWorst = maxf(_fltWorst, dicStats.sim_ms + dicStats.tier_ms)
	_intStep += 1
	if _intStep == SCENARIOS[_intRun].get("steps", STEPS):
		var intFrames: int = SCENARIOS[_intRun].get("steps", STEPS) - SCENARIOS[_intRun].get("warmup", WARMUP)
		var vc2NearGap := _nodHorde.nearest_gap_stats()
		print("%-8s zombies %5d | sim %.2f ms | tiers %.2f ms | worst frame %.2f ms | chasing %d | near %d mid %d far %d | flow rebuild %.0f ms | gap to nearest zombie within 12 m: median %.2f m, worst 5%% %.2f m" % [
			SCENARIOS[_intRun].name, _nodHorde.intCount, _fltSim / intFrames, _fltTiers / intFrames, _fltWorst, dicStats.chasing,
			dicStats.near, dicStats.mid, dicStats.far, dicStats.flow_ms, vc2NearGap.x, vc2NearGap.y])
		_nodHorde.free()
		_nodHorde = null
	return false
