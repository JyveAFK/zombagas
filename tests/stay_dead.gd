extends SceneTree
## Headless check of the Horde's "stay dead" switch in the real main scene:
##
##   godot --headless --fixed-fps 60 --path . -s res://tests/stay_dead.gd
##
## Kills a mix of zombies (some in 3D next to the player, some far away,
## the last ones in the arrays) with bolStayDead on, waits for the bodies
## to sink, and checks exactly those zombies left the horde, every other
## one is still there, and the 3D body pool still matches its zombies.
## Then turns it off and checks a killed zombie comes back instead.

const KILLS := 40

var _nodMain: Node3D
var _nodHorde: Horde
var _intFrame := 0
var _intStartCount := 0
var _fltKilledSeedArray := PackedFloat32Array()
var _fltKeptSeedArray := PackedFloat32Array()
var _strFailArray := PackedStringArray()
var _bolChurn := false
var _intMaxPoolSeen := 0


func _initialize() -> void:
	_nodMain = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_nodMain)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	if _intFrame == 2:
		_nodHorde = _nodMain.get("nodHorde")
		var nodPlayer: Player = _nodMain.get("nodPlayer")
		nodPlayer.bolTestInput = true
		nodPlayer.bolInvulnerable = true
		_nodHorde.fltAggroRadius = 500.0
		_nodHorde.bolStayDead = true
		_nodHorde.fltCorpseTime = 1.0
	if _intFrame == 400:
		# the horde has closed in: kill the nearest ones (in 3D), some far
		# ones, and the last few in the arrays
		_intStartCount = _nodHorde.intCount
		var intPickArray := PackedInt32Array()
		var vc3Player := (_nodMain.get("nodPlayer") as Node3D).global_position
		var objOrder := range(_intStartCount)
		objOrder.sort_custom(func(intA: int, intB: int) -> bool:
			return _nodHorde.vc2PosArray[intA].distance_squared_to(Vector2(vc3Player.x, vc3Player.z)) < _nodHorde.vc2PosArray[intB].distance_squared_to(Vector2(vc3Player.x, vc3Player.z)))
		for intAt in 20:
			intPickArray.append(objOrder[intAt])
		for intAt in 10:
			intPickArray.append(objOrder[_intStartCount - 1 - intAt * 7])
		for intIndex in range(_intStartCount - 10, _intStartCount):
			if not intPickArray.has(intIndex):
				intPickArray.append(intIndex)
		var intNearKilled := 0
		for intIndex in _intStartCount:
			if intPickArray.has(intIndex):
				_fltKilledSeedArray.append(_nodHorde.fltTintSeedArray[intIndex])
				_nodHorde.intStateArray[intIndex] = Horde.STATE_DEAD
				_nodHorde.fltStateTimeArray[intIndex] = 0.0
				if _nodHorde.intTierArray[intIndex] == Horde.TIER_NEAR:
					intNearKilled += 1
			else:
				_fltKeptSeedArray.append(_nodHorde.fltTintSeedArray[intIndex])
		print("killed %d of %d (%d of them in 3D)" % [_fltKilledSeedArray.size(), _intStartCount, intNearKilled])
		if intNearKilled == 0:
			_fail("no 3D zombies among the killed, test didn't cover the pool")
	if _intFrame == 400 + 60 * 3:
		print("horde now %d (expected %d)" % [_nodHorde.intCount, _fltKeptSeedArray.size()])
		if _nodHorde.intCount != _fltKeptSeedArray.size():
			_fail("wrong count after removal")
		var fltNowArray := _nodHorde.fltTintSeedArray.duplicate()
		fltNowArray.sort()
		_fltKeptSeedArray.sort()
		if fltNowArray != _fltKeptSeedArray:
			_fail("the zombies left aren't exactly the ones not killed")
		_check_pool()
		_bolChurn = true
	if _bolChurn and _intFrame < 400 + 60 * 3 + 600:
		# churn: kill the zombie nearest the player and a random one every
		# few frames, checking the 3D pool stays in step every frame
		if _intFrame % 30 == 0:
			_nodHorde.intStateArray[_nearest()] = Horde.STATE_DEAD
		if _intFrame % 4 == 0:
			_nodHorde.intStateArray[randi() % _nodHorde.intCount] = Horde.STATE_DEAD
		_check_pool(true)
	if _intFrame == 400 + 60 * 3 + 600:
		_bolChurn = false
		print("after churn: horde %d, %d kills" % [_nodHorde.intCount, _nodHorde.dicStats.kills])
		_check_pool()
		# now the other way: a killed zombie respawns
		_nodHorde.bolStayDead = false
		_intStartCount = _nodHorde.intCount
		_nodHorde.intStateArray[0] = Horde.STATE_DEAD
		_nodHorde.fltStateTimeArray[0] = 0.0
	if _intFrame == 400 + 60 * 3 + 600 + 180:
		print("respawn mode: horde %d -> %d, zombie 0 state %d" % [_intStartCount, _nodHorde.intCount, _nodHorde.intStateArray[0]])
		if _nodHorde.intCount != _intStartCount or _nodHorde.intStateArray[0] == Horde.STATE_DEAD:
			_fail("killed zombie didn't come back with bolStayDead off")
		_check_pool()
		print("stay_dead: OK" if _strFailArray.is_empty() else "stay_dead: FAILED: " + ", ".join(_strFailArray))
		quit(0 if _strFailArray.is_empty() else 1)
		return true
	return false


func _nearest() -> int:
	var vc3Player := (_nodMain.get("nodPlayer") as Node3D).global_position
	var vc2Player := Vector2(vc3Player.x, vc3Player.z)
	var intBest := 0
	for intIndex in _nodHorde.intCount:
		if _nodHorde.intStateArray[intIndex] != Horde.STATE_DEAD and _nodHorde.vc2PosArray[intIndex].distance_squared_to(vc2Player) < _nodHorde.vc2PosArray[intBest].distance_squared_to(vc2Player):
			intBest = intIndex
	return intBest


## Every 3D body in use belongs to a zombie that points back at it.
func _check_pool(bolQuiet := false) -> void:
	var intUsed := 0
	for intSlot in Horde.MAX_NEAR:
		var intAgent: int = _nodHorde.get("_intSlotAgentArray")[intSlot]
		if intAgent == -1:
			continue
		intUsed += 1
		if intAgent >= _nodHorde.intCount or _nodHorde.get("_intAgentSlotArray")[intAgent] != intSlot:
			_fail("3D pool slot %d out of step" % intSlot)
	for intIndex in _nodHorde.intCount:
		var intSlot: int = _nodHorde.get("_intAgentSlotArray")[intIndex]
		if intSlot != -1 and _nodHorde.get("_intSlotAgentArray")[intSlot] != intIndex:
			_fail("zombie %d points at the wrong 3D body" % intIndex)
	_intMaxPoolSeen = maxi(_intMaxPoolSeen, intUsed)
	if not bolQuiet:
		print("  3D pool: %d bodies in use (most seen %d), all matched" % [intUsed, _intMaxPoolSeen])


func _fail(strText: String) -> void:
	_strFailArray.append(strText)
	push_error("FAIL: " + strText)
