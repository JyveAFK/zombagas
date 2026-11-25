extends SceneTree
## Headless check of the level's rules in the real main scene:
##
##   godot --headless --fixed-fps 60 --path . -s res://tests/level_flow.gd
##   godot --headless --fixed-fps 60 --path . -s res://tests/level_flow.gd -- win
##
## Default run: hurts the player and walks them onto a health pickup (it
## heals and goes away), lets health regrow with no zombies about (only up
## to the regen cap), then stands them in the horde until the grabbing
## zombies kill them (death screen, controls locked).
## "win": walks the player to the objective's edge and checks the win
## screen comes up. Exit code 1 if anything is off.

var _nodMain: Node3D
var _nodPlayer: Player
var _nodHorde: Horde
var _nodHud: GameHud
var _intFrame := 0
var _strPhase := "start"
var _intPhaseFrame := 0
var _strFailArray := PackedStringArray()
var _bolWinRun := false
var _fltMark := 0.0
var _nodPickup: HealthPickup


func _initialize() -> void:
	_bolWinRun = OS.get_cmdline_user_args().has("win")
	_nodMain = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_nodMain)


func _process(_fltDelta: float) -> bool:
	_intFrame += 1
	_intPhaseFrame += 1
	if _intFrame == 2:
		_nodPlayer = _nodMain.get("nodPlayer")
		_nodHorde = _nodMain.get("nodHorde")
		_nodHud = _nodMain.get("nodGameHud")
		_nodPlayer.bolTestInput = true
		if _nodHud == null or _nodHud.nodObjective == null:
			_fail("GameHud or its Objective missing")
			return _finish()
		_go("win_walk" if _bolWinRun else "pickup")
		return false
	if _intFrame < 2:
		return false
	match _strPhase:
		"pickup":
			if _intPhaseFrame == 1:
				_nodHorde.set_count(0)  # nothing to grab us in this part
				_nodPlayer.take_damage(60.0)
				_fltMark = _nodPlayer.fltHealth
				_nodPickup = _nodMain.get_node("Level/Pickups").get_child(0) as HealthPickup
				_teleport(_nodPickup.global_position + Vector3(0, 0.2, 3.0))
			# walk onto it
			_nodPlayer.vc2TestMove = _move_toward(_nodPickup.global_position)
			if not _nodPickup.bolAvailable:
				var fltGained := _nodPlayer.fltHealth - _fltMark
				print("pickup: %.0f -> %.0f health (+%.0f)" % [_fltMark, _nodPlayer.fltHealth, fltGained])
				if absf(fltGained - _nodPickup.fltHealAmount) > 1.0:
					_fail("pickup healed %.1f, expected %.1f" % [fltGained, _nodPickup.fltHealAmount])
				if _nodPickup.visible:
					_fail("used pickup still showing")
				_nodPlayer.vc2TestMove = Vector2.ZERO
				_go("regen")
			elif _intPhaseFrame > 300:
				_fail("never reached the pickup")
				_go("regen")
		"regen":
			if _intPhaseFrame == 1:
				_nodPlayer.take_damage(_nodPlayer.fltHealth - 30.0)
				_fltMark = _nodPlayer.fltHealth
			var fltWait := _nodPlayer.fltRegenDelay + 8.0
			if _intPhaseFrame == int(fltWait * 60.0):
				var fltCap := _nodPlayer.fltMaxHealth * _nodPlayer.fltRegenCap
				var fltExpect := minf(_fltMark + _nodPlayer.fltRegenRate * 8.0, fltCap)
				print("regen: %.0f -> %.1f health after %.0f s (expected about %.1f, cap %.0f)" % [_fltMark, _nodPlayer.fltHealth, fltWait, fltExpect, fltCap])
				if absf(_nodPlayer.fltHealth - fltExpect) > 1.5 or _nodPlayer.fltHealth > fltCap + 0.01:
					_fail("regen off")
				_go("swarm")
		"swarm":
			if _intPhaseFrame == 1:
				_nodPlayer.heal(999.0)
				_nodHorde.fltAggroRadius = 500.0
				_nodHorde.set_count(800)
			if _intPhaseFrame % 300 == 0:
				print("  swarm %2d s: health %5.1f, grabbing %d" % [_intPhaseFrame / 60.0, _nodPlayer.fltHealth, _nodPlayer.intGrabbers])
			if _nodPlayer.bolDead:
				print("died after %.1f s in the horde" % (_intPhaseFrame / 60.0))
				if _nodHud.intState != GameHud.STATE_DEAD or not _nodHud.nodMessage.visible:
					_fail("no death screen")
				if not _nodPlayer.bolControlsLocked:
					_fail("controls not locked after dying")
				_go("after")
			elif _intPhaseFrame > 60 * 120:
				_fail("still alive after 120 s in the horde")
				return _finish()
		"after":
			if _intPhaseFrame == 60:
				print("death screen: ", _nodHud.nodTitle.text, " | ", _nodHud.nodBody.text.replace("\n", " | "))
				return _finish()
		"win_walk":
			if _intPhaseFrame == 1:
				_nodHorde.set_count(0)
				var vc3Goal := _nodHud.nodObjective.global_position
				_teleport(vc3Goal + Vector3(0, 0.2, _nodHud.nodObjective.fltReachRadius + 3.0))
			_nodPlayer.vc2TestMove = _move_toward(_nodHud.nodObjective.global_position)
			if _nodHud.intState == GameHud.STATE_WON:
				print("won: ", _nodHud.nodTitle.text, " | ", _nodHud.nodBody.text.replace("\n", " | "))
				if not _nodPlayer.bolControlsLocked or not _nodHud.nodMessage.visible:
					_fail("win screen or control lock missing")
				return _finish()
			if _intPhaseFrame > 600:
				_fail("never won")
				return _finish()
	return false


func _go(strPhase: String) -> void:
	_strPhase = strPhase
	_intPhaseFrame = 0


func _teleport(vc3Pos: Vector3) -> void:
	_nodPlayer.global_position = vc3Pos
	_nodPlayer.velocity = Vector3.ZERO
	_nodPlayer.reset_physics_interpolation()


## Test movement input (x right, y back, camera relative) that walks to vc3Pos.
func _move_toward(vc3Pos: Vector3) -> Vector2:
	var vc3Local: Vector3 = (_nodPlayer.get_node("CameraYaw") as Node3D).global_basis.inverse() * (vc3Pos - _nodPlayer.global_position)
	var vc2Move := Vector2(vc3Local.x, vc3Local.z)
	return vc2Move.normalized() if vc2Move.length() > 0.05 else Vector2.ZERO


func _fail(strText: String) -> void:
	_strFailArray.append(strText)
	push_error("FAIL: " + strText)


func _finish() -> bool:
	if _strFailArray.is_empty():
		print("level_flow: OK")
	else:
		print("level_flow: FAILED: ", ", ".join(_strFailArray))
	quit(0 if _strFailArray.is_empty() else 1)
	return true
