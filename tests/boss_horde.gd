extends SceneTree
## Headless check of the boss zombies:
##
##   godot --headless --fixed-fps 60 --path . -s res://tests/boss_horde.gd
##
## Spawns a horde with bosses, then checks: the bosses are bigger and
## tougher, a hit knocks a boss back less than a normal zombie, a knockdown
## only staggers it, killing one heals the player by fltBossKillHeal (and
## emits boss_killed), and swarming bosses keep more room around them and
## stop further from the player than normal zombies. Exit code 1 on failure.

const COUNT := 800
const BOSSES := 4
const SWARM_FRAMES := 600

var _nodHorde: Horde
var _nodPlayer: Player
var _intFrame := 0
var _strFailArray := PackedStringArray()
var _fltSignalHeal := -1.0


func _initialize() -> void:
	for strAction in ["move_left", "move_right", "move_forward", "move_back", "sprint", "attack"]:
		InputMap.add_action(strAction)
	_nodPlayer = (load("res://player/player.tscn") as PackedScene).instantiate() as Player
	root.add_child(_nodPlayer)
	_nodPlayer.bolTestInput = true
	_nodHorde = Horde.new()
	_nodHorde.fltArenaHalf = 80.0
	_nodHorde.nodPlayer = _nodPlayer
	_nodHorde.nodCamera = _nodPlayer.nodCamera
	_nodHorde.intInitialCount = COUNT
	_nodHorde.intBossCount = BOSSES
	root.add_child(_nodHorde)
	_nodPlayer.nodHorde = _nodHorde
	_nodHorde.boss_killed.connect(func(_vc3Position: Vector3, fltHealed: float) -> void: _fltSignalHeal = fltHealed)
	var nodGround := StaticBody3D.new()
	var nodShape := CollisionShape3D.new()
	nodShape.shape = WorldBoundaryShape3D.new()
	nodGround.add_child(nodShape)
	root.add_child(nodGround)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	if _intFrame == 5:
		_check_spawn()
		_check_hits()
		# now let everything swarm the (invulnerable) player
		_nodPlayer.bolInvulnerable = true
		_nodHorde.fltAggroRadius = 500.0
		for intIndex in _nodHorde.intCount:
			if _nodHorde.intStateArray[intIndex] >= Horde.STATE_STAGGER:
				_nodHorde.intStateArray[intIndex] = Horde.STATE_IDLE
				_nodHorde.fltStateTimeArray[intIndex] = 0.0
		# bring the bosses in close so they reach the player within the test
		for intBoss in _boss_indices():
			_nodHorde.vc2PosArray[intBoss] = Vector2(cos(intBoss * 1.7), sin(intBoss * 1.7)) * 12.0
	if _intFrame == 5 + SWARM_FRAMES:
		_check_swarm()
		if _strFailArray.is_empty():
			print("PASS")
			quit(0)
		else:
			print("FAIL: ", ", ".join(_strFailArray))
			quit(1)
		return true
	return false


func _boss_indices() -> PackedInt32Array:
	var intOutArray := PackedInt32Array()
	for intIndex in _nodHorde.intCount:
		if _nodHorde.intBossArray[intIndex] != 0:
			intOutArray.append(intIndex)
	return intOutArray


func _check_spawn() -> void:
	var intBossArray := _boss_indices()
	print("bosses: %d (stats %d), roster: %s" % [intBossArray.size(), _nodHorde.dicStats.bosses,
			"boss models" if _nodHorde.boss_roster() == _nodHorde.resBossRoster else "normal models scaled up"])
	_expect(intBossArray.size() == BOSSES, "expected %d bosses, got %d" % [BOSSES, intBossArray.size()])
	for intBoss in intBossArray:
		var fltScale := _nodHorde.fltScaleArray[intBoss]
		print("  boss %d: scale %.2f, size %.2f, health %.0f, speed %.2f" % [intBoss, fltScale,
				_nodHorde.fltSizeArray[intBoss], _nodHorde.fltHealthArray[intBoss], _nodHorde.fltSpeedArray[intBoss]])
		_expect(fltScale > 1.3, "boss %d isn't bigger (scale %.2f)" % [intBoss, fltScale])
		_expect(_nodHorde.fltHealthArray[intBoss] == _nodHorde.fltBossHealth, "boss %d health" % intBoss)


## Put zombie intIndex 1.5 m in front of the player (+ its extra reach).
func _place_in_front(intIndex: int) -> void:
	_nodHorde.vc2PosArray[intIndex] = Vector2(0.0, -1.5 - _nodHorde.boss_reach(intIndex))
	_nodHorde.vc2VelocityArray[intIndex] = Vector2.ZERO
	_nodHorde.intStateArray[intIndex] = Horde.STATE_CHASE
	# the spatial hash is rebuilt each step: run one so the hit can find it
	_nodHorde.step(0.0)


func _hit(fltDamage: float, bolKnockdown: bool) -> int:
	return _nodHorde.hit_arc(Vector3.ZERO, Vector2(0.0, -1.0), 2.3, 0.6, {
		"damage": fltDamage, "knockback": 6.0, "sideways": 0.0, "knockdown": bolKnockdown, "max_targets": 1,
	})


func _check_hits() -> void:
	var intBoss := _boss_indices()[0]
	var intNormal := BOSSES + 10
	# clear the space in front of the player of everyone else
	for intIndex in _nodHorde.intCount:
		if _nodHorde.vc2PosArray[intIndex].length() < 6.0:
			_nodHorde.vc2PosArray[intIndex] += Vector2(20.0, 20.0)

	_place_in_front(intNormal)
	_hit(10.0, false)
	var fltNormalKnock := _nodHorde.vc2VelocityArray[intNormal].length()
	_nodHorde.vc2PosArray[intNormal] = Vector2(30.0, 30.0)

	_place_in_front(intBoss)
	var intHits := _hit(10.0, true)
	var fltBossKnock := _nodHorde.vc2VelocityArray[intBoss].length()
	print("knockback: normal %.2f m/s, boss %.2f m/s; knockdown hit left the boss in state %d" % [
			fltNormalKnock, fltBossKnock, _nodHorde.intStateArray[intBoss]])
	_expect(intHits == 1, "the boss in front wasn't hit")
	_expect(fltBossKnock < fltNormalKnock * 0.5, "the boss was knocked back too far")
	_expect(_nodHorde.intStateArray[intBoss] == Horde.STATE_STAGGER, "a knockdown should only stagger a boss")

	# kill it: the player gets health back
	_nodPlayer.take_damage(60.0)
	var fltBefore := _nodPlayer.fltHealth
	var intSwings := 0
	while _nodHorde.intStateArray[intBoss] != Horde.STATE_DEAD and intSwings < 100:
		_place_in_front(intBoss)
		_hit(45.0, false)
		intSwings += 1
	var fltGained := _nodPlayer.fltHealth - fltBefore
	print("boss killed in %d hits of 45; player health %.0f -> %.0f (+%.0f), boss_killed said +%.0f, boss kills %d" % [
			intSwings, fltBefore, _nodPlayer.fltHealth, fltGained, _fltSignalHeal, _nodHorde.dicStats.boss_kills])
	_expect(_nodHorde.intStateArray[intBoss] == Horde.STATE_DEAD, "the boss didn't die")
	_expect(intSwings >= 10, "the boss died too easily (%d hits)" % intSwings)
	_expect(is_equal_approx(fltGained, _nodHorde.fltBossKillHeal), "killing the boss healed %.1f, not %.1f" % [fltGained, _nodHorde.fltBossKillHeal])
	_expect(is_equal_approx(_fltSignalHeal, fltGained), "boss_killed reported %.1f healed" % _fltSignalHeal)
	_expect(_nodHorde.dicStats.boss_kills == 1, "boss kill not counted")
	# bring it straight back for the swarm part
	_nodHorde.fltStateTimeArray[intBoss] = Horde.CORPSE_TIME + Horde.SINK_TIME
	_nodHorde.step(0.016)
	_expect(_nodHorde.intBossArray[intBoss] == 1 and _nodHorde.fltHealthArray[intBoss] == _nodHorde.fltBossHealth,
			"a respawned boss should be a boss again at full health")


func _check_swarm() -> void:
	var vc2Player := Vector2(_nodPlayer.global_position.x, _nodPlayer.global_position.z)
	var fltBossGapArray := PackedFloat32Array()
	var fltBossDistArray := PackedFloat32Array()
	for intBoss in _boss_indices():
		var fltBest := INF
		for intOther in _nodHorde.intCount:
			if intOther != intBoss and _nodHorde.intStateArray[intOther] < Horde.STATE_DOWN:
				fltBest = minf(fltBest, _nodHorde.vc2PosArray[intBoss].distance_to(_nodHorde.vc2PosArray[intOther]))
		fltBossGapArray.append(fltBest)
		fltBossDistArray.append(_nodHorde.vc2PosArray[intBoss].distance_to(vc2Player))
	var vc2NormalGap := _nodHorde.nearest_gap_stats()
	var fltNormalClosest := INF
	for intIndex in _nodHorde.intCount:
		if _nodHorde.intBossArray[intIndex] == 0:
			fltNormalClosest = minf(fltNormalClosest, _nodHorde.vc2PosArray[intIndex].distance_to(vc2Player))
	print("after swarming %d frames: bosses' nearest neighbours %s m, bosses %s m from the player" % [
			SWARM_FRAMES, _fmt(fltBossGapArray), _fmt(fltBossDistArray)])
	print("  normal zombies near the player: median nearest neighbour %.2f m, closest to the player %.2f m" % [
			vc2NormalGap.x, fltNormalClosest])
	print("  tiers: near %d, mid %d (boss %d), far %d (boss %d); sim %.2f ms, tiers %.2f ms" % [
			_nodHorde.dicStats.near, _nodHorde.dicStats.mid, _nodHorde.dicStats.boss_mid,
			_nodHorde.dicStats.far, _nodHorde.dicStats.boss_far, _nodHorde.dicStats.sim_ms, _nodHorde.dicStats.tier_ms])
	var intClose := 0
	var fltGapSum := 0.0
	for intIndex in fltBossDistArray.size():
		if fltBossDistArray[intIndex] < 4.0:
			intClose += 1
			fltGapSum += fltBossGapArray[intIndex]
			_expect(fltBossDistArray[intIndex] > fltNormalClosest + 0.1, "a boss stopped as close as the normal zombies")
	_expect(intClose > 0, "no boss reached the player")
	if intClose > 0:
		_expect(fltGapSum / intClose > vc2NormalGap.x + 0.1, "bosses near the player are packed as tight as normal zombies")


func _fmt(fltValueArray: PackedFloat32Array) -> String:
	var strPartArray := PackedStringArray()
	for fltValue in fltValueArray:
		strPartArray.append("%.2f" % fltValue)
	return "[" + ", ".join(strPartArray) + "]"


func _expect(bolOk: bool, strWhat: String) -> void:
	if not bolOk:
		_strFailArray.append(strWhat)
		print("  FAIL: ", strWhat)
