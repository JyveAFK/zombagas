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

var _player: Node3D
var _cam: Camera3D
var _horde: Horde
var _run := -1
var _i := 0
var _sim := 0.0
var _tiers := 0.0
var _worst := 0.0


func _initialize() -> void:
	_player = Node3D.new()
	root.add_child(_player)
	_cam = Camera3D.new()
	_player.add_child(_cam)
	_cam.position = Vector3(0.55, 1.7, 2.3)


func _process(_delta: float) -> bool:
	if _horde == null:
		_run += 1
		if _run >= SCENARIOS.size():
			return true
		_horde = Horde.new()
		_horde.arena_half = 80.0
		_horde.player = _player
		_horde.camera = _cam
		_horde.initial_count = SCENARIOS[_run].count
		if SCENARIOS[_run].swarm:
			_horde.aggro_radius = 500.0
		root.add_child(_horde)
		_horde.set_process(false)
		_i = 0
		_sim = 0.0
		_tiers = 0.0
		_worst = 0.0
		return false

	var t := _i * DT
	if not SCENARIOS[_run].swarm:
		_player.position = Vector3(cos(t * 0.2) * 15.0, 0.0, sin(t * 0.2) * 15.0)
	else:
		_player.position = Vector3.ZERO
	_horde.step(DT)
	_horde.flow.finish()  # keep the field fresh; this loop runs faster than real frames
	var s := _horde.stats
	if _i >= SCENARIOS[_run].get("warmup", WARMUP):
		_sim += s.sim_ms
		_tiers += s.tier_ms
		_worst = maxf(_worst, s.sim_ms + s.tier_ms)
	_i += 1
	if _i == SCENARIOS[_run].get("steps", STEPS):
		var frames: int = SCENARIOS[_run].get("steps", STEPS) - SCENARIOS[_run].get("warmup", WARMUP)
		var near_gap := _horde.nearest_gap_stats()
		print("%-8s zombies %5d | sim %.2f ms | tiers %.2f ms | worst frame %.2f ms | chasing %d | near %d mid %d far %d | flow rebuild %.0f ms | gap to nearest zombie within 12 m: median %.2f m, worst 5%% %.2f m" % [
			SCENARIOS[_run].name, _horde.count, _sim / frames, _tiers / frames, _worst, s.chasing,
			s.near, s.mid, s.far, s.flow_ms, near_gap.x, near_gap.y])
		_horde.free()
		_horde = null
	return false
