extends SceneTree
## Bakes boss sprites in memory and takes screenshots of bosses in the level
## at each distance tier. Needs a display (in a container use xvfb-run):
##
##   xvfb-run godot --fixed-fps 30 --path . --rendering-method gl_compatibility -s res://tests/boss_shots.gd -- <out_dir> [model_scale]
##
## Until there are boss models, the normal zombie model stands in for one:
## it is baked with the boss settings (boss cell height, and model_scale as
## if its own rig were that much taller, default 1). Nothing is saved over
## the game's bakes. Writes boss_sheet.png (the colour sheet), then
## boss_near.png (a boss in 3D among the horde), boss_mid.png (billboards)
## and boss_far.png (far triangles), and checks the boss sheet's size.

var _strDir := "."
var _fltModelScale := 1.0
var _nodMain: Node3D
var _intFrame := 0
var _resBake: SpriteBake
var _intFailures := 0


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strDir = strArgArray[0]
	if strArgArray.size() > 1:
		_fltModelScale = strArgArray[1].to_float()
	_bake.call_deferred()


func _bake() -> void:
	var nodBaker := (load("res://zombies/sprite_baker.tscn") as PackedScene).instantiate() as SpriteBaker
	var resStandIn := ZombieRoster.new()
	var resVariant := (nodBaker.resRoster.variant_of(0)).duplicate() as ZombieVariant
	resVariant.fltModelScale = _fltModelScale
	resStandIn.resVariantArray.append(resVariant)
	resStandIn.resMaterial = nodBaker.resRoster.resMaterial
	nodBaker.resBossRoster = resStandIn
	root.add_child(nodBaker)
	_resBake = await nodBaker.bake(true)
	nodBaker.queue_free()
	if _resBake == null:
		print("FAIL: boss bake returned nothing")
		quit(1)
		return
	var strReason := SpriteBaker.unusable_reason(_resBake)
	var intWant := SpriteBaker.cell_height(nodBaker.intBossCellHeight)
	print("boss bake: cells %d x %d, %.2f m shots, sprite %.2f x %.2f m, %.0f KB, %s" % [_resBake.intCellWidth,
			_resBake.intCellHeight, _resBake.fltCaptureHeight, _resBake.fltSpriteWidth, _resBake.fltSpriteHeight,
			_resBake.size_bytes() / 1024.0, "OK" if strReason == "" else "FAIL: " + strReason])
	if strReason != "" or _resBake.intCellHeight != intWant:
		_intFailures += 1
	var resSheet := _resBake.resLayerArray[0].duplicate() as Image
	if resSheet.is_compressed():
		resSheet.decompress()
	resSheet.clear_mipmaps()
	resSheet.save_png(_strDir.path_join("boss_sheet.png"))
	_nodMain = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(_nodMain)


func _process(_fltDelta: float) -> bool:
	if _nodMain == null:
		return false
	_intFrame += 1
	var nodPlayer: Player = _nodMain.get("nodPlayer")
	var nodHorde: Horde = _nodMain.get("nodHorde")
	if _intFrame == 2:
		(_nodMain.get("nodHud") as Label).visible = false
		nodPlayer.bolTestInput = true
		nodPlayer.bolInvulnerable = true
		nodHorde.call("_set_boss_sprites", _resBake)
	if _intFrame == 3:
		# the camera looks along -Z from behind the player
		_line_up(nodHorde, nodPlayer, 5.0)
	if _intFrame == 40:
		_shot("boss_near")
		_line_up(nodHorde, nodPlayer, 22.0)
	if _intFrame == 60:
		_shot("boss_mid")
		_line_up(nodHorde, nodPlayer, 66.0)
	if _intFrame == 80:
		_shot("boss_far")
		print("boss_shots: %s" % ("all OK" if _intFailures == 0 else "%d failure(s)" % _intFailures))
		quit(1 if _intFailures > 0 else 0)
		return true
	return false


## Stand the bosses side by side fltDistance metres in front of the camera,
## facing it and standing still, with normal zombies around them.
func _line_up(nodHorde: Horde, nodPlayer: Player, fltDistance: float) -> void:
	var nodCamera := nodPlayer.nodCamera
	var vc3Forward := -nodCamera.global_basis.z
	var vc2Forward := Vector2(vc3Forward.x, vc3Forward.z).normalized()
	var vc2Right := Vector2(-vc2Forward.y, vc2Forward.x)
	var vc2Cam := Vector2(nodCamera.global_position.x, nodCamera.global_position.z)
	var intBoss := 0
	var intNormal := 0
	for intIndex in nodHorde.intCount:
		var vc2Pos := Vector2.ZERO
		if nodHorde.intBossArray[intIndex] != 0:
			vc2Pos = vc2Cam + vc2Forward * fltDistance + vc2Right * (intBoss - 1.0) * fltDistance * 0.12
			intBoss += 1
		elif intNormal < 12:
			vc2Pos = vc2Cam + vc2Forward * (fltDistance + 1.5 + (intNormal % 3) * 1.4) + vc2Right * ((intNormal / 3.0) - 1.8) * 1.6
			intNormal += 1
		else:
			continue
		nodHorde.vc2PosArray[intIndex] = vc2Pos
		nodHorde.vc2VelocityArray[intIndex] = Vector2.ZERO
		nodHorde.intStateArray[intIndex] = Horde.STATE_CHASE
		var fltYaw := atan2(-(vc2Cam - vc2Pos).x, -(vc2Cam - vc2Pos).y)
		nodHorde.fltYawArray[intIndex] = fltYaw
		nodHorde.fltTargetYawArray[intIndex] = fltYaw
	# chasing, so they walk toward the camera and face it
	nodHorde.fltAggroRadius = fltDistance + 4.0


func _shot(strName: String) -> void:
	var resImage := root.get_texture().get_image()
	resImage.save_png(_strDir.path_join(strName + ".png"))
	var dicStats: Dictionary = (_nodMain.get("nodHorde") as Horde).dicStats
	print("saved %s: 3D %d, boss billboards %d, boss far triangles %d" % [strName, dicStats.near, dicStats.boss_mid, dicStats.boss_far])
	if (strName == "boss_mid" and dicStats.boss_mid == 0) or (strName == "boss_far" and dicStats.boss_far == 0):
		print("FAIL: no boss sprites drawn in ", strName)
		_intFailures += 1
