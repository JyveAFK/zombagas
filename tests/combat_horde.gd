extends SceneTree
## Headless check of the bat against a crowd:
##
##   godot --headless --fixed-fps 60 --path . -s res://tests/combat_horde.gd
##
## Lets COUNT zombies swarm a standing player, then plays a script of
## inputs (taps, a charged swing, a barge) and prints what each one hit,
## how far the knocked zombies flew, how many went down or died, and the
## horde's CPU time while it all happens. Fails (exit code 1) if a move
## that should land hits nothing.

const COUNT := 1500
const WARMUP := 900  # frames of swarming before the first swing
## [frame (after warmup), held?] - press/release script for the attack button
const SCRIPT := [
	[0, true], [6, false],      # tap: forehand
	[20, true], [26, false],    # tap: backhand (combo)
	[40, true], [46, false],    # tap: forehand
	[120, true], [190, false],  # hold ~1.1 s: full charge, heavy swing on release
	[215, true], [220, false],  # tap in the follow-through: shoulder barge
	[330, true], [338, false],  # a short hold (below the threshold): still a quick swing
]
## Frame at which a barge is started directly (no charged swing first), to
## check it ploughs into a crowd that has closed in again.
const FORCED_BARGE := 480
const END := 600

var _nodHorde: Horde
var _nodPlayer: Player
var _intFrame := 0
var _intLastSwings := 0
var _intLastHits := 0
var _strFailArray := PackedStringArray()
var _fltSimMs := 0.0
var _intSimFrames := 0
var _dicMoveHits := {}


func _initialize() -> void:
	for strAction in ["move_left", "move_right", "move_forward", "move_back", "sprint", "attack"]:
		InputMap.add_action(strAction)
	_nodPlayer = (load("res://player/player.tscn") as PackedScene).instantiate() as Player
	root.add_child(_nodPlayer)
	_nodPlayer.bolTestInput = true
	_nodPlayer.bolInvulnerable = true  # this test is about the swings, not surviving
	_nodHorde = Horde.new()
	_nodHorde.fltArenaHalf = 80.0
	_nodHorde.nodPlayer = _nodPlayer
	_nodHorde.nodCamera = _nodPlayer.nodCamera
	_nodHorde.intInitialCount = COUNT
	_nodHorde.fltAggroRadius = 500.0
	root.add_child(_nodHorde)
	_nodPlayer.nodHorde = _nodHorde
	# a floor for the player to stand on
	var nodGround := StaticBody3D.new()
	var nodShape := CollisionShape3D.new()
	nodShape.shape = WorldBoundaryShape3D.new()
	nodGround.add_child(nodShape)
	root.add_child(nodGround)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	var intT := _intFrame - WARMUP
	if intT >= 0:
		_fltSimMs += _nodHorde.dicStats.sim_ms + _nodHorde.dicStats.tier_ms
		_intSimFrames += 1
		if intT == FORCED_BARGE:
			_nodPlayer._start(Player.ACT_BARGE)
		for objStep in SCRIPT:
			if objStep[0] == intT:
				_nodPlayer.bolTestAttackHeld = objStep[1]
		if _nodPlayer.intSwings != _intLastSwings or _nodPlayer.intHitsLanded != _intLastHits:
			var strMove: String = ["none", "light", "charge", "heavy", "barge"][_nodPlayer._intAction]
			if _nodPlayer.intSwings != _intLastSwings:
				print("frame %d: %s started (forehand %s, charge %.2f)" % [intT, strMove, _nodPlayer._bolForehand, _nodPlayer._fltCharge])
			if _nodPlayer.intHitsLanded != _intLastHits:
				var intNew := _nodPlayer.intHitsLanded - _intLastHits
				print("frame %d:   %s hit %d" % [intT, strMove, intNew])
				_dicMoveHits[strMove] = _dicMoveHits.get(strMove, 0) + intNew
			_intLastSwings = _nodPlayer.intSwings
			_intLastHits = _nodPlayer.intHitsLanded
		if intT % 60 == 0:
			var dicCounts := _state_counts()
			print("frame %d: chasing %d, staggered %d, down %d, dead %d, grabbing %d, kills %d" % [
					intT, dicCounts[Horde.STATE_CHASE], dicCounts[Horde.STATE_STAGGER], dicCounts[Horde.STATE_DOWN],
					dicCounts[Horde.STATE_DEAD], _nodHorde.intGrabbing, _nodHorde.dicStats.kills])
		if intT >= END:
			_report()
			return true
	return false


func _state_counts() -> Dictionary:
	var dicCounts := {0: 0, 1: 0, 2: 0, 3: 0, 4: 0}
	for intIndex in _nodHorde.intCount:
		dicCounts[_nodHorde.intStateArray[intIndex]] += 1
	return dicCounts


func _report() -> void:
	print("hits by move: ", _dicMoveHits)
	print("swings %d, hits %d, kills %d" % [_nodPlayer.intSwings, _nodPlayer.intHitsLanded, _nodHorde.dicStats.kills])
	print("horde CPU during the fight: %.2f ms/frame (sim + tiers)" % (_fltSimMs / maxi(_intSimFrames, 1)))
	for strMove in ["light", "heavy", "barge"]:
		if _dicMoveHits.get(strMove, 0) == 0:
			_strFailArray.append("%s hit nothing" % strMove)
	if _nodPlayer.intSwings != 7:
		_strFailArray.append("expected 7 swings, got %d" % _nodPlayer.intSwings)
	if _strFailArray.is_empty():
		print("PASS")
	else:
		print("FAIL: ", ", ".join(_strFailArray))
		quit(1)
