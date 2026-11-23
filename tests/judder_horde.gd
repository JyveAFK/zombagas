extends SceneTree
## Headless check for crowd judder around a player who stands still.
##
##   godot --headless --path . -s res://tests/judder_horde.gd
##
## Every zombie chases a player standing at the origin. After the horde has
## packed in (WARMUP), it records each frame's movement of the zombies within
## MEASURE_RADIUS of the player and prints:
##   still: share of those zombies moving less than 2 mm per frame
##   reversals: share of moving frames where a zombie goes back the way it
##     came (a back-and-forth twitch); smooth walking is close to 0
##   jolt: average change in per-frame movement (mm); smooth motion is small
##   even/odd: movement on even frames vs odd frames; 1.0 means no frame
##     parity, far from 1.0 means half the crowd moves in lockstep
## Add "-- --walk" to have the player walk a slow circle instead (measured
## around the player's position).

const COUNT := 1500
const DT := 1.0 / 60.0
const WARMUP := 2400
const MEASURE := 600
const MEASURE_RADIUS := 8.0

var _nodPlayer: Node3D
var _nodHorde: Horde
var _intStep := 0
var _vc2LastPosArray := PackedVector2Array()
var _vc2LastMoveArray := PackedVector2Array()
var _intMovingFrames := 0
var _intReversals := 0
var _intStillFrames := 0
var _intSamples := 0
var _fltJolt := 0.0
var _fltMoveSum := 0.0
var _fltMoveEven := 0.0
var _fltMoveOdd := 0.0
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
	var vc2Player := Vector2(_nodPlayer.position.x, _nodPlayer.position.z)
	_nodHorde.step(DT)
	_nodHorde.objFlow.finish()
	_intStep += 1
	var intCount := _nodHorde.intCount
	if _intStep == WARMUP:
		_vc2LastPosArray = _nodHorde.vc2PosArray.duplicate()
		_vc2LastMoveArray.resize(intCount)
		_vc2LastMoveArray.fill(Vector2.ZERO)
	elif _intStep > WARMUP:
		var fltFrameMove := 0.0
		for intIndex in intCount:
			var vc2Pos := _nodHorde.vc2PosArray[intIndex]
			var vc2Move := vc2Pos - _vc2LastPosArray[intIndex]
			var vc2LastMove := _vc2LastMoveArray[intIndex]
			_vc2LastPosArray[intIndex] = vc2Pos
			_vc2LastMoveArray[intIndex] = vc2Move
			if vc2Pos.distance_to(vc2Player) > MEASURE_RADIUS or _intStep == WARMUP + 1:
				continue
			_intSamples += 1
			var fltMove := vc2Move.length()
			fltFrameMove += fltMove
			_fltMoveSum += fltMove
			_fltJolt += (vc2Move - vc2LastMove).length()
			if fltMove < 0.002:
				_intStillFrames += 1
			else:
				_intMovingFrames += 1
				if vc2Move.dot(vc2LastMove) < 0.0:
					_intReversals += 1
		if _intStep % 2 == 0:
			_fltMoveEven += fltFrameMove
		else:
			_fltMoveOdd += fltFrameMove
	if _intStep == WARMUP + MEASURE:
		var intRing := 0
		var fltNearest := 99.0
		for intIndex in intCount:
			var fltDist := _nodHorde.vc2PosArray[intIndex].distance_to(vc2Player)
			fltNearest = minf(fltNearest, fltDist)
			if fltDist < 2.5:
				intRing += 1
		var vc2Gap := _nodHorde.nearest_gap_stats()
		print("crowd: within 2.5 m %d | nearest %.2f m | gap to nearest zombie: median %.2f m, worst 5%% %.2f m" % [
			intRing, fltNearest, vc2Gap.x, vc2Gap.y])
		print("judder: zombies within %.0f m: %.0f | avg speed %.2f m/s | still %.0f%% | reversals %.1f%% | jolt %.2f mm | even/odd %.2f | sim %.2f ms" % [
			MEASURE_RADIUS, float(_intSamples) / (MEASURE - 1), _fltMoveSum / maxi(_intSamples, 1) / DT,
			100.0 * _intStillFrames / maxi(_intSamples, 1),
			100.0 * _intReversals / maxi(_intMovingFrames, 1),
			1000.0 * _fltJolt / maxi(_intSamples, 1),
			_fltMoveEven / maxf(_fltMoveOdd, 0.000001), _nodHorde.dicStats.sim_ms])
		_nodHorde.free()
		return true
	return false
