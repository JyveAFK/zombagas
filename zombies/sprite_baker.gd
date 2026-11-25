class_name SpriteBaker
extends Node
## Bakes every zombie model into sprites for the distant tiers.
##
## Scene: zombies/sprite_baker.tscn. It holds a SubViewport with a
## transparent background and its own WorldEnvironment, an orthographic
## Camera3D, and one instance of zombie.tscn that gets photographed.
## The zombie is drawn unlit (shaders/zombie_bake.gdshader): the sprites are
## lit in game from the baked normals, so they match the scene's lighting.
##
## Output per model: a colour sheet and a normal sheet (normal in red/green).
## The colour sheet's alpha also carries the tint group, so the sprites get
## the same clothing colours as the 3D zombies: 0 is empty, and
## GROUP_ALPHA + group * GROUP_ALPHA_STEP is solid with that group (DXT5
## keeps alpha far more exactly than colour, so the groups survive
## compression). Each sheet is COLS x ROWS cells, each intCellHeight pixels
## tall and cell_width() wide (about 2:3, width:height). Both are kept even,
## so every sheet side is a multiple of 4: S3TC compression works in 4 x 4
## blocks and would otherwise pad the sheet, which then no longer lines up
## with its cells.
##   row 0: front walk cycle (FRAMES cells), side view, rear view
##   row 1: off-angle walk cycle (FRAMES cells), FAR_POSES reaching poses
## The off-angle and side views are mirrored in the shader for the other side.
##
## Run this scene on its own (F6 in the editor) to get the baker screen:
##   Import zombies  runs ZombieImporter.import_models() (the same as
##                   tools/import_zombies.gd): models in zombies/models/
##                   become variants in the roster.
##   Cell height / In-game scale  the sprite size settings (see below). They
##                   start from the saved bake, so they stay as you left them.
##   Boss cell height / Boss scale  the same for the boss models (resBossRoster).
##                   Bosses are drawn bigger, so they get bigger cells.
##   Bake zombies    photographs every normal model and saves BAKED_PATH.
##   Bake bosses     photographs every boss model and saves BOSS_BAKED_PATH.
## Do that whenever you add or change a model or want another sprite size.
## The settings are saved in the bake, and the horde sizes its billboards and
## far triangles from it. The game never bakes by itself: it uses the saved
## bake and warns in the Output panel if it looks out of date.
##
## The screen lives in the scene (the Status CanvasLayer), so its look can be
## edited. While baking it shows the model, view and pass being captured, a
## progress bar, and a preview of the latest shot. The same lines go to the
## Output panel. For a bake from the command line, set bolBakeOnStart (and
## bolQuitWhenDone), or pass -- --bake (zombies, then bosses if there are
## any) or -- --bake-bosses (bosses only).

signal baked(result: SpriteBake)

const FRAMES := 8
const FAR_POSES := 2
const COLS := FRAMES + 2
const ROWS := 2
const SIDE_CELL := Vector2i(FRAMES, 0)
const REAR_CELL := Vector2i(FRAMES + 1, 0)
const FAR_POSE_CELL := Vector2i(FRAMES, 1)
## Cell shape, width / height. The camera frames CAPTURE_H metres of height
## and CAPTURE_H * CELL_ASPECT of width; fltSpriteScale only changes the size
## the sprites are drawn in game.
const CELL_ASPECT := 2.0 / 3.0
const CAPTURE_H := 2.0
const DEFAULT_CELL_HEIGHT := 96
## How far (radians) the off-angle view is turned from facing the camera.
const OFF_ANGLE := 0.6
## Small turns either side of facing the camera, so reaching arms aren't
## hidden behind the body.
const FAR_POSE_TURN := [-0.35, 0.35]
const GROUP_ALPHA := 0.55
const GROUP_ALPHA_STEP := 0.15
const BAKED_PATH := "res://zombies/baked/zombie_sprites.res"
const BOSS_BAKED_PATH := "res://zombies/baked/boss_sprites.res"
const DEFAULT_BOSS_CELL_HEIGHT := 160
## Height of the shared zombie rig, hair included, for fitting the camera
## to big models (fltBossCaptureHeight 0).
const RIG_HEIGHT := 1.9
const BAKE_SHADER := preload("res://shaders/zombie_bake.gdshader")

@export var resRoster: ZombieRoster = preload("res://zombies/zombie_roster.tres")

@export_group("Sprite size")
## Pixels per sprite cell, top to bottom. The width follows at about 2:3
## (96 gives 64 x 96, 128 gives 86 x 128). Odd values are rounded up to even.
## Higher is sharper up close but costs memory (each sheet is 10 x 2 cells,
## per model, colour and normals).
@export_range(32, 512, 2, "suffix:px") var intCellHeight := DEFAULT_CELL_HEIGHT
## How big the sprites are drawn in game, height and width together: 1 is the
## same size as the 3D zombie, 1.1 is 10% bigger. Doesn't change the
## pictures, only how large the billboards and far triangles are.
@export_range(0.25, 4.0, 0.01) var fltSpriteScale := 1.0

@export_group("Boss sprites")
## The boss models (zombies/boss_roster.tres), baked by Bake bosses.
@export var resBossRoster: ZombieRoster = preload("res://zombies/boss_roster.tres")
## Pixels per boss sprite cell, top to bottom (width at about 2:3). Bosses
## are drawn bigger than normal zombies (Horde.fltBossScale), so they need
## more pixels to stay as sharp: 160 suits bosses about 1.6x the size.
@export_range(32, 512, 2, "suffix:px") var intBossCellHeight := DEFAULT_BOSS_CELL_HEIGHT
## Like fltSpriteScale, for the boss sprites (on top of Horde.fltBossScale).
@export_range(0.25, 4.0, 0.01) var fltBossSpriteScale := 1.0
## Metres of height the camera frames for the boss shots. 0 fits it to the
## tallest boss model (its ZombieVariant.fltModelScale), never less than
## the normal 2 m.
@export_range(0.0, 8.0, 0.05, "suffix:m") var fltBossCaptureHeight := 0.0

@export_group("Anti-aliasing")
## These only affect the bake: the baker draws into its own SubViewport, so
## the project's and the editor viewport's anti-aliasing settings don't
## reach it. Rebake after changing them.
##
## Render each shot this many times bigger and shrink it to the cell size,
## averaging the pixels: smooths edges and also the texture detail inside the
## zombie (which MSAA can't). 2 = 4 samples per pixel, 3 = 9, 4 = 16. Costs
## bake time only, not game memory.
@export_range(1, 4, 1, "suffix:x") var intSupersample := 2
## Multisample anti-aliasing on the bake viewport: smooths the outline and
## edges between parts of the model.
@export var enmMsaa: Viewport.MSAA = Viewport.MSAA_4X
## Screen-space anti-aliasing on the bake viewport (FXAA blurs a little,
## SMAA is sharper). It works on the finished picture, so it can soften the
## baked normals and tint-group borders slightly; supersampling is usually
## the better choice.
@export var enmScreenSpaceAa: Viewport.ScreenSpaceAA = Viewport.SCREEN_SPACE_AA_DISABLED

@export_group("")
## Compress the sheets to S3TC: colour as DXT5, normals as DXT1.
@export var bolCompress := true
## Bake and save straight away when the scene is run on its own, without
## waiting for the Bake button (also: run with -- --bake).
@export var bolBakeOnStart := false
## Close the window as soon as a bake started by bolBakeOnStart is saved.
@export var bolQuitWhenDone := false

@onready var nodViewport: SubViewport = $SubViewport
@onready var nodCamera: Camera3D = $SubViewport/Camera3D
@onready var nodZombie: Zombie = $SubViewport/Zombie

var _resBakeMaterial: ShaderMaterial
var _nodStatusLabel: Label
var _nodProgressBar: ProgressBar
var _nodPreview: TextureRect
var _nodCellHeightSpin: SpinBox
var _nodScaleSpin: SpinBox
var _nodCellSizeLabel: Label
var _nodWorldSizeLabel: Label
var _nodBossCellHeightSpin: SpinBox
var _nodBossScaleSpin: SpinBox
var _nodBossCellSizeLabel: Label
var _nodBossWorldSizeLabel: Label
var _nodSavedLabel: Label
var _nodImportButton: Button
var _nodBakeButton: Button
var _nodBakeBossesButton: Button
var _fltLastPrinted := -1.0
var _bolBusy := false


var _intCellW := 64
var _intCellH := DEFAULT_CELL_HEIGHT
var _fltCaptureH := CAPTURE_H


func _ready() -> void:
	nodCamera.keep_aspect = Camera3D.KEEP_HEIGHT
	var bolStandAlone := get_tree().current_scene == self
	if bolStandAlone:
		_load_saved_settings()
	_apply_cell_size(intCellHeight, CAPTURE_H)
	_setup_status()
	if not bolStandAlone:
		return
	_setup_controls()
	if get_window():
		get_window().title = "Sprite baker"
	var strArgArray := OS.get_cmdline_user_args()
	if bolBakeOnStart or "--bake" in strArgArray or "--bake-bosses" in strArgArray:
		if not "--bake-bosses" in strArgArray:
			await bake_and_save(false)
		if resBossRoster and resBossRoster.appearance_count() > 0:
			await bake_and_save(true)
		if bolQuitWhenDone or DisplayServer.get_name() == "headless":
			get_tree().quit()
	else:
		_set_status("Ready. Import zombies after adding or changing models, then Bake zombies (and Bake bosses).", 0.0)


## Bake with the current settings and save to BAKED_PATH (bolBosses: the
## boss models, to BOSS_BAKED_PATH). Returns true if it was saved.
func bake_and_save(bolBosses := false) -> bool:
	_set_busy(true)
	var resResult: SpriteBake = await bake(bolBosses)
	var bolSaved := false
	var strPath := BOSS_BAKED_PATH if bolBosses else BAKED_PATH
	if resResult:
		_set_status("Saving to %s ..." % strPath, 1.0)
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute(strPath.get_base_dir())
		var intError := ResourceSaver.save(resResult, strPath)
		if intError == OK:
			bolSaved = true
			_set_status("Done. Baked %d %s model(s) at %d x %d px (%.2f m tall shots) and saved them to %s (%.0f KB)." % [
				resResult.resLayerArray.size(), "boss" if bolBosses else "zombie", resResult.intCellWidth,
				resResult.intCellHeight, resResult.fltCaptureHeight, strPath, resResult.size_bytes() / 1024.0], 1.0)
		else:
			_set_status("FAILED to save %s: %s" % [strPath, error_string(intError)], 1.0)
	if get_window() and get_tree().current_scene == self:
		get_window().title = "Sprite baker"
	_update_saved_label()
	_set_busy(false)
	return bolSaved


## Cell height actually used for a requested height: even, so the
## two-row sheets are a multiple of 4 pixels tall.
static func cell_height(intHeight: int) -> int:
	return maxi(intHeight + intHeight % 2, 2)


## Cell width in pixels for a cell intHeight pixels tall: the nearest even
## number to 2:3, so the ten-column sheets are a multiple of 4 pixels wide.
static func cell_width(intHeight: int) -> int:
	return maxi(roundi(cell_height(intHeight) * CELL_ASPECT * 0.5) * 2, 2)


## Why resBake can't be used at all ("" if it can): missing, empty, or its
## sheets don't fit its own cell size.
static func unusable_reason(resBake: SpriteBake) -> String:
	if resBake == null:
		return "there is no saved bake"
	if resBake.resLayerArray.is_empty() or resBake.resLayerArray.size() != resBake.resNormalLayerArray.size():
		return "the saved bake has no sprite sheets"
	var resImage := resBake.resLayerArray[0]
	if resImage.get_width() != resBake.intCellWidth * COLS or resImage.get_height() != resBake.intCellHeight * ROWS:
		return ("the saved bake's sheets are %d x %d px, which doesn't fit its %d x %d px cells"
				+ " (made by an older baker that allowed odd cell sizes; baking again fixes it)") % [
			resImage.get_width(), resImage.get_height(), resBake.intCellWidth, resBake.intCellHeight]
	return ""


## A note if resBake is usable but out of date for this roster ("" if not).
## Zombie models the bake doesn't have use its last model's sprites.
static func stale_reason(resBake: SpriteBake, resRosterIn: ZombieRoster) -> String:
	if resBake == null or resRosterIn == null:
		return ""
	var intCount := resRosterIn.appearance_count()
	if resBake.resLayerArray.size() != intCount:
		return "the saved bake has %d zombie model(s) but the roster has %d" % [resBake.resLayerArray.size(), intCount]
	return ""


## Photograph every model (bolBosses: every boss model, with the boss
## settings). Returns null when nothing can be rendered (headless runs) or
## the roster is empty.
func bake(bolBosses := false) -> SpriteBake:
	if DisplayServer.get_name() == "headless":
		_set_status("Can't bake sprites in a headless run: nothing is rendered.", 0.0)
		baked.emit(null)
		return null
	var resModels := resBossRoster if bolBosses else resRoster
	if resModels == null or resModels.resVariantArray.is_empty():
		_set_status(("Nothing to bake: there are no boss models. Put them in zombies/models/bosses/ and press Import zombies first."
				if bolBosses else "Nothing to bake: the roster has no zombie models. Press Import zombies first."), 0.0)
		baked.emit(null)
		return null

	var fltCapture := boss_capture_height() if bolBosses else CAPTURE_H
	_apply_cell_size(intBossCellHeight if bolBosses else intCellHeight, fltCapture)
	await RenderingServer.frame_post_draw
	_resBakeMaterial = ShaderMaterial.new()
	_resBakeMaterial.shader = BAKE_SHADER
	var resResult := SpriteBake.new()
	resResult.intCellWidth = _intCellW
	resResult.intCellHeight = _intCellH
	resResult.fltCaptureHeight = fltCapture
	resResult.fltSpriteHeight = fltCapture * (fltBossSpriteScale if bolBosses else fltSpriteScale)
	resResult.fltSpriteWidth = resResult.fltSpriteHeight * _intCellW / _intCellH
	var intModelCount := resModels.appearance_count()
	_set_status("Starting sprite bake: %d model(s) ..." % intModelCount, 0.0)
	await RenderingServer.frame_post_draw
	if not await _calibrate():
		_set_status("FAILED: the viewport returned no image while calibrating.", 0.0)
		baked.emit(null)
		return null
	# Captures are most of the work; compression gets the last part of the bar.
	var fltCaptureShare := 0.9 if bolCompress else 1.0
	for intModel in intModelCount:
		var strModelName := _model_name(resModels, intModel)
		nodZombie.set_appearance(resModels, intModel)
		nodZombie.set_body_scale(1.0)
		_copy_material_params(resModels.material_of(intModel))
		nodZombie.nodBody.material_override = _resBakeMaterial
		var resAlbedo := Image.create(_intCellW * COLS, _intCellH * ROWS, false, Image.FORMAT_RGBA8)
		var resNormal := Image.create(_intCellW * COLS, _intCellH * ROWS, false, Image.FORMAT_RGBA8)
		var objShotArray := []  # [cell, rotation, animation, t01, label]
		for intFrame in FRAMES:
			var fltT := float(intFrame) / FRAMES
			objShotArray.append([Vector2i(intFrame, 0), PI, nodZombie.strWalkAnimation, fltT,
					"front walk, frame %d of %d" % [intFrame + 1, FRAMES]])
			objShotArray.append([Vector2i(intFrame, 1), PI + OFF_ANGLE, nodZombie.strWalkAnimation, fltT,
					"off-angle walk, frame %d of %d" % [intFrame + 1, FRAMES]])
		objShotArray.append([SIDE_CELL, PI + PI * 0.5, nodZombie.strWalkAnimation, 0.0, "side view"])
		objShotArray.append([REAR_CELL, 0.0, nodZombie.strWalkAnimation, 0.0, "rear view"])
		for intPose in FAR_POSES:
			objShotArray.append([FAR_POSE_CELL + Vector2i(intPose, 0), PI + FAR_POSE_TURN[intPose],
					nodZombie.strFarPoseAnimation, float(intPose) / FAR_POSES,
					"reaching pose %d of %d" % [intPose + 1, FAR_POSES]])
		for intShot in objShotArray.size():
			var objShot: Array = objShotArray[intShot]
			nodZombie.rotation.y = objShot[1]
			nodZombie.pose(objShot[2], objShot[3])
			for intPass in 2:
				var fltDone := (intModel + (intShot * 2.0 + intPass) / (objShotArray.size() * 2.0)) / intModelCount
				_set_status("Model %d of %d (%s): %s, %s pass" % [intModel + 1, intModelCount, strModelName,
						objShot[4], "colour" if intPass == 0 else "normal"], fltDone * fltCaptureShare)
				_resBakeMaterial.set_shader_parameter("normal_pass", intPass == 1)
				if not await _capture(resAlbedo if intPass == 0 else resNormal, objShot[0], intPass == 1):
					_set_status("FAILED: the viewport returned no image for model %d (%s), %s." % [
							intModel + 1, strModelName, objShot[4]], fltDone * fltCaptureShare)
					baked.emit(null)
					return null
		_set_status("Model %d of %d (%s): packing tint groups and mipmaps" % [intModel + 1, intModelCount, strModelName],
				float(intModel + 1) / intModelCount * fltCaptureShare)
		await RenderingServer.frame_post_draw
		_move_groups_to_alpha(resAlbedo, resNormal)
		resAlbedo.generate_mipmaps()
		resNormal.convert(Image.FORMAT_RGB8)  # no alpha, so it compresses to DXT1
		resNormal.generate_mipmaps()
		resResult.resLayerArray.append(resAlbedo)
		resResult.resNormalLayerArray.append(resNormal)

	if bolCompress:
		var bolOk := true
		var intSheetCount := resResult.resLayerArray.size() * 2
		var intSheet := 0
		for resListArray in [resResult.resLayerArray, resResult.resNormalLayerArray]:
			for resImage: Image in resListArray:
				_set_status("Compressing sheet %d of %d ..." % [intSheet + 1, intSheetCount],
						fltCaptureShare + (1.0 - fltCaptureShare) * intSheet / intSheetCount)
				intSheet += 1
				await RenderingServer.frame_post_draw
				if resImage.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB if resListArray == resResult.resLayerArray else Image.COMPRESS_SOURCE_GENERIC) != OK:
					bolOk = false
		if not bolOk:
			push_warning("SpriteBaker: compression failed; keeping uncompressed sheets.")

	_set_status("Sprite bake finished: %d model(s)." % intModelCount, 1.0)
	baked.emit(resResult)
	return resResult


## Metres of height the boss shots frame: fltBossCaptureHeight, or (0) fit
## to the tallest boss model, rounded up to 10 cm, at least CAPTURE_H.
func boss_capture_height() -> float:
	if fltBossCaptureHeight > 0.0:
		return fltBossCaptureHeight
	var fltTallest := 1.0
	if resBossRoster:
		for resVariant in resBossRoster.resVariantArray:
			if resVariant:
				fltTallest = maxf(fltTallest, resVariant.fltModelScale)
	return maxf(CAPTURE_H, ceilf(fltTallest * RIG_HEIGHT * 1.05 * 10.0) / 10.0)


## The normal pass wrote the tint group into blue (group / 3). Move it into
## the colour sheet's alpha and clear blue so the normals compress cleanly.
func _move_groups_to_alpha(resAlbedo: Image, resNormal: Image) -> void:
	for intY in resAlbedo.get_height():
		for intX in resAlbedo.get_width():
			var colAlbedo := resAlbedo.get_pixel(intX, intY)
			var colNormal := resNormal.get_pixel(intX, intY)
			if colAlbedo.a >= 0.5:
				colAlbedo.a = GROUP_ALPHA + roundf(colNormal.b * 3.0) * GROUP_ALPHA_STEP
			else:
				colAlbedo.a = 0.0
			resAlbedo.set_pixel(intX, intY, colAlbedo)
			resNormal.set_pixel(intX, intY, Color(colNormal.r, colNormal.g, 0.0, colNormal.a))


## The bake shader needs the body material's texture and tint groups.
func _copy_material_params(resMaterial: Material) -> void:
	var resTexture: Texture2D
	if resMaterial is ShaderMaterial:
		resTexture = resMaterial.get_shader_parameter("albedo_texture")
		for strParam in ["tint_ids", "tint_group_count", "tint_base", "tint_colors", "tint_color_count", "tint_variation"]:
			var objValue = resMaterial.get_shader_parameter(strParam)
			if objValue != null:
				_resBakeMaterial.set_shader_parameter(strParam, objValue)
	elif resMaterial is BaseMaterial3D:
		resTexture = resMaterial.albedo_texture
	_resBakeMaterial.set_shader_parameter("albedo_texture", resTexture)


## Draw a flat card facing the camera in the normal pass: its normal should
## read back as 0.5. If it doesn't, this renderer doesn't convert the output
## to sRGB, so switch the encoding off.
func _calibrate() -> bool:
	var nodCard := MeshInstance3D.new()
	var resQuad := QuadMesh.new()
	resQuad.size = Vector2(_fltCaptureH * 2.0, _fltCaptureH * 2.0)
	nodCard.mesh = resQuad
	nodCard.position = Vector3(0.0, _fltCaptureH * 0.5, 0.0)
	nodCard.material_override = _resBakeMaterial
	nodViewport.add_child(nodCard)
	nodZombie.visible = false
	_resBakeMaterial.set_shader_parameter("normal_pass", true)
	_resBakeMaterial.set_shader_parameter("output_to_srgb", true)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var resImage := nodViewport.get_texture().get_image()
	nodCard.queue_free()
	nodZombie.visible = true
	if resImage == null or resImage.is_empty():
		return false
	var vc2Centre := Vector2i(floori(resImage.get_width() * 0.5), floori(resImage.get_height() * 0.5))
	var fltRed := resImage.get_pixel(vc2Centre.x, vc2Centre.y).r
	_resBakeMaterial.set_shader_parameter("output_to_srgb", absf(fltRed - 0.5) < 0.1)
	return true


func _capture(resAtlas: Image, objCell: Vector2i, bolNormalPass: bool) -> bool:
	# two frames so the new pose is surely in the captured image
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var resImage := nodViewport.get_texture().get_image()
	if resImage == null or resImage.is_empty():
		return false
	resImage.convert(Image.FORMAT_RGBA8)
	if intSupersample > 1:
		resImage = _downsample(resImage, intSupersample, bolNormalPass)
	resAtlas.blit_rect(resImage, Rect2i(0, 0, _intCellW, _intCellH), objCell * Vector2i(_intCellW, _intCellH))
	return true


## Shrink a supersampled shot by intFactor, averaging each intFactor x
## intFactor block. Alpha is the share of covered samples; colour (or the
## normal) is averaged over the covered samples only, so the transparent
## background doesn't darken the edges. In the normal pass blue holds the
## tint group (group / 3), which mustn't be blended: it takes the group
## most of the covered samples have.
func _downsample(resImage: Image, intFactor: int, bolNormalPass: bool) -> Image:
	var intInW := resImage.get_width()
	var intOutW := ceili(float(intInW) / intFactor)
	var intOutH := ceili(float(resImage.get_height()) / intFactor)
	var bytInArray := resImage.get_data()
	var bytOutArray := PackedByteArray()
	bytOutArray.resize(intOutW * intOutH * 4)
	var intSamples := intFactor * intFactor
	var intGroupCountArray := PackedInt32Array([0, 0, 0, 0])
	for intOutY in intOutH:
		for intOutX in intOutW:
			var fltR := 0.0
			var fltG := 0.0
			var fltB := 0.0
			var fltA := 0.0
			intGroupCountArray.fill(0)
			for intSubY in intFactor:
				var intRow := (intOutY * intFactor + intSubY) * intInW
				for intSubX in intFactor:
					var intIndex := (intRow + intOutX * intFactor + intSubX) * 4
					var fltSampleA := bytInArray[intIndex + 3] / 255.0
					fltR += bytInArray[intIndex] * fltSampleA
					fltG += bytInArray[intIndex + 1] * fltSampleA
					fltB += bytInArray[intIndex + 2] * fltSampleA
					fltA += fltSampleA
					if bolNormalPass and fltSampleA >= 0.5:
						intGroupCountArray[clampi(roundi(bytInArray[intIndex + 2] * 3.0 / 255.0), 0, 3)] += 1
			var intOut := (intOutY * intOutW + intOutX) * 4
			if fltA > 0.0:
				bytOutArray[intOut] = clampi(roundi(fltR / fltA), 0, 255)
				bytOutArray[intOut + 1] = clampi(roundi(fltG / fltA), 0, 255)
				if bolNormalPass:
					var intBest := 0
					for intGroup in range(1, 4):
						if intGroupCountArray[intGroup] > intGroupCountArray[intBest]:
							intBest = intGroup
					bytOutArray[intOut + 2] = roundi(intBest * 255.0 / 3.0)
				else:
					bytOutArray[intOut + 2] = clampi(roundi(fltB / fltA), 0, 255)
			bytOutArray[intOut + 3] = clampi(roundi(fltA * 255.0 / intSamples), 0, 255)
	return Image.create_from_data(intOutW, intOutH, false, Image.FORMAT_RGBA8, bytOutArray)


func _model_name(resModels: ZombieRoster, intModel: int) -> String:
	var resVariant := resModels.variant_of(intModel)
	if resVariant and resVariant.strDisplayName != "":
		return resVariant.strDisplayName
	return "model %d" % (intModel + 1)


## Show a line on the overlay (and the window title when run on its own),
## and print it. Progress is 0..1.
func _set_status(strText: String, fltProgress: float) -> void:
	if _nodStatusLabel:
		_nodStatusLabel.text = strText
	if _nodProgressBar:
		_nodProgressBar.value = fltProgress * 100.0
	var bolStandAlone := is_inside_tree() and get_tree().current_scene == self
	if bolStandAlone and get_window():
		get_window().title = "Sprite baker: %d%%" % roundi(fltProgress * 100.0)
	# Print every line except per-shot ones, which only print every 10%.
	if not strText.begins_with("Model ") or strText.ends_with("mipmaps") or fltProgress - _fltLastPrinted >= 0.1:
		_fltLastPrinted = fltProgress
		print("[SpriteBaker %3d%%] %s" % [roundi(fltProgress * 100.0), strText.replace("\n", " ")])


## Start the settings from the saved bake, so the screen shows what the game
## uses. Without a saved bake the Inspector values stay.
func _load_saved_settings() -> void:
	var resSaved := _saved_bake(BAKED_PATH)
	# Keep the size even from a bake that can't be used, so a broken bake
	# can be redone at the size it was meant to be.
	if resSaved and resSaved.intCellHeight > 0:
		intCellHeight = cell_height(resSaved.intCellHeight)
		fltSpriteScale = resSaved.fltSpriteHeight / CAPTURE_H
	var resBossSaved := _saved_bake(BOSS_BAKED_PATH)
	if resBossSaved and resBossSaved.intCellHeight > 0:
		intBossCellHeight = cell_height(resBossSaved.intCellHeight)
		fltBossSpriteScale = resBossSaved.fltSpriteHeight / maxf(resBossSaved.fltCaptureHeight, 0.01)


static func _saved_bake(strPath: String, bolFresh := false) -> SpriteBake:
	if not ResourceLoader.exists(strPath):
		return null
	if bolFresh:
		return ResourceLoader.load(strPath, "", ResourceLoader.CACHE_MODE_REPLACE) as SpriteBake
	return load(strPath) as SpriteBake


## Size the bake viewport for cells intHeight pixels tall and frame
## fltCapture metres of height.
func _apply_cell_size(intHeight: int, fltCapture: float) -> void:
	_intCellH = cell_height(intHeight)
	_intCellW = cell_width(intHeight)
	_fltCaptureH = fltCapture
	nodCamera.size = fltCapture
	nodCamera.position = Vector3(0.0, fltCapture * 0.5, maxf(5.0, fltCapture * 2.5))
	nodCamera.far = maxf(20.0, fltCapture * 6.0)
	nodViewport.size = Vector2i(_intCellW, _intCellH) * intSupersample
	nodViewport.msaa_3d = enmMsaa
	nodViewport.screen_space_aa = enmScreenSpaceAa


## Hook up the screen's controls (built into the scene under Status/Panel/Box,
## or added here if the scene doesn't have them).
func _setup_controls() -> void:
	var nodBox := get_node_or_null("Status/Panel/Box") as VBoxContainer
	if nodBox == null:
		return
	if nodBox.get_node_or_null("Settings") == null:
		build_controls(nodBox, null)
	_nodCellHeightSpin = nodBox.get_node_or_null("Settings/CellHeight") as SpinBox
	_nodScaleSpin = nodBox.get_node_or_null("Settings/Scale") as SpinBox
	_nodCellSizeLabel = nodBox.get_node_or_null("Settings/CellSize") as Label
	_nodWorldSizeLabel = nodBox.get_node_or_null("Settings/WorldSize") as Label
	if nodBox.get_node_or_null("Settings/BossCellHeight") == null:
		build_boss_controls(nodBox, null)
	_nodBossCellHeightSpin = nodBox.get_node_or_null("Settings/BossCellHeight") as SpinBox
	_nodBossScaleSpin = nodBox.get_node_or_null("Settings/BossScale") as SpinBox
	_nodBossCellSizeLabel = nodBox.get_node_or_null("Settings/BossCellSize") as Label
	_nodBossWorldSizeLabel = nodBox.get_node_or_null("Settings/BossWorldSize") as Label
	_nodSavedLabel = nodBox.get_node_or_null("SavedLabel") as Label
	_nodImportButton = nodBox.get_node_or_null("Buttons/ImportButton") as Button
	_nodBakeButton = nodBox.get_node_or_null("Buttons/BakeButton") as Button
	_nodBakeBossesButton = nodBox.get_node_or_null("Buttons/BakeBossesButton") as Button
	for objPair: Array in [[_nodCellHeightSpin, intCellHeight], [_nodScaleSpin, fltSpriteScale],
			[_nodBossCellHeightSpin, intBossCellHeight], [_nodBossScaleSpin, fltBossSpriteScale]]:
		var nodSpin := objPair[0] as SpinBox
		if nodSpin:
			nodSpin.set_value_no_signal(objPair[1])
			nodSpin.value_changed.connect(_on_settings_changed)
	if _nodImportButton:
		_nodImportButton.pressed.connect(_on_import_pressed)
	if _nodBakeButton:
		_nodBakeButton.pressed.connect(_on_bake_pressed)
	if _nodBakeBossesButton:
		_nodBakeBossesButton.pressed.connect(_on_bake_bosses_pressed)
	_on_settings_changed(0.0)
	_update_saved_label()


func _on_settings_changed(_fltValue: float) -> void:
	if _nodCellHeightSpin:
		intCellHeight = cell_height(roundi(_nodCellHeightSpin.value))
	if _nodScaleSpin:
		fltSpriteScale = _nodScaleSpin.value
	var intWidth := cell_width(intCellHeight)
	var intHeight := cell_height(intCellHeight)
	if _nodCellSizeLabel:
		_nodCellSizeLabel.text = "%d x %d px per cell (sheet %d x %d)" % [intWidth, intHeight, intWidth * COLS, intHeight * ROWS]
	if _nodWorldSizeLabel:
		var fltHeight := CAPTURE_H * fltSpriteScale
		_nodWorldSizeLabel.text = "%.2f x %.2f m in game" % [fltHeight * intWidth / intHeight, fltHeight]
	if _nodBossCellHeightSpin:
		intBossCellHeight = cell_height(roundi(_nodBossCellHeightSpin.value))
	if _nodBossScaleSpin:
		fltBossSpriteScale = _nodBossScaleSpin.value
	var intBossWidth := cell_width(intBossCellHeight)
	var intBossHeight := cell_height(intBossCellHeight)
	if _nodBossCellSizeLabel:
		_nodBossCellSizeLabel.text = "%d x %d px per cell (sheet %d x %d)" % [intBossWidth, intBossHeight,
				intBossWidth * COLS, intBossHeight * ROWS]
	if _nodBossWorldSizeLabel:
		var fltBossCapture := boss_capture_height()
		var fltBossHeight := fltBossCapture * fltBossSpriteScale
		_nodBossWorldSizeLabel.text = "%.2f m shots, %.2f x %.2f m in game before the horde's boss scale" % [
				fltBossCapture, fltBossHeight * intBossWidth / intBossHeight, fltBossHeight]


func _on_import_pressed() -> void:
	if _bolBusy:
		return
	_set_busy(true)
	_set_status("Importing zombie models from %s ..." % ZombieImporter.MODELS_DIR, 0.0)
	await RenderingServer.frame_post_draw
	var strReport := ZombieImporter.import_models()
	print(strReport)
	resRoster = ResourceLoader.load(ZombieImporter.ROSTER_PATH, "", ResourceLoader.CACHE_MODE_REPLACE_DEEP) as ZombieRoster
	resBossRoster = ResourceLoader.load(ZombieImporter.BOSS_ROSTER_PATH, "", ResourceLoader.CACHE_MODE_REPLACE_DEEP) as ZombieRoster
	var intCount := resRoster.appearance_count() if resRoster else 0
	var intBossCount := resBossRoster.appearance_count() if resBossRoster else 0
	_set_status("Imported %d zombie model(s) and %d boss model(s). Press Bake zombies and Bake bosses to update the sprites.\n%s" % [
			intCount, intBossCount, strReport], 1.0)
	_on_settings_changed(0.0)
	_update_saved_label()
	_set_busy(false)


func _on_bake_pressed() -> void:
	if _bolBusy:
		return
	await bake_and_save(false)


func _on_bake_bosses_pressed() -> void:
	if _bolBusy:
		return
	await bake_and_save(true)


func _set_busy(bolBusy: bool) -> void:
	_bolBusy = bolBusy
	for nodControl: Button in [_nodImportButton, _nodBakeButton, _nodBakeBossesButton]:
		if nodControl:
			nodControl.disabled = bolBusy
	for nodSpin: SpinBox in [_nodCellHeightSpin, _nodScaleSpin, _nodBossCellHeightSpin, _nodBossScaleSpin]:
		if nodSpin:
			nodSpin.editable = not bolBusy


func _update_saved_label() -> void:
	if _nodSavedLabel == null:
		return
	var strBossLine := "Saved boss bake: not needed yet (no boss models; bosses use the zombie sprites)."
	if resBossRoster and resBossRoster.appearance_count() > 0:
		strBossLine = _saved_line("Saved boss bake", _saved_bake(BOSS_BAKED_PATH, true), resBossRoster)
	_nodSavedLabel.text = _saved_line("Saved bake", _saved_bake(BAKED_PATH, true), resRoster) + "\n" + strBossLine


static func _saved_line(strTitle: String, resSaved: SpriteBake, resModels: ZombieRoster) -> String:
	var strReason := unusable_reason(resSaved)
	if strReason != "":
		return "%s: none usable (%s)." % [strTitle, strReason]
	var strText := "%s: %d model(s), %d x %d px, %.2f m shots, scale %.2f." % [strTitle, resSaved.resLayerArray.size(),
			resSaved.intCellWidth, resSaved.intCellHeight, resSaved.fltCaptureHeight,
			resSaved.fltSpriteHeight / maxf(resSaved.fltCaptureHeight, 0.01)]
	var strStale := stale_reason(resSaved, resModels)
	if strStale != "":
		strText += " Out of date: %s." % strStale
	return strText


## Find the Status overlay in the scene; build a default one only if the
## scene doesn't have it.
func _setup_status() -> void:
	if get_node_or_null("Status") == null:
		build_status_ui(self, false)
	_nodStatusLabel = get_node_or_null("Status/Panel/Box/StatusLabel") as Label
	_nodProgressBar = get_node_or_null("Status/Panel/Box/ProgressBar") as ProgressBar
	_nodPreview = get_node_or_null("Status/Panel/Box/Preview") as TextureRect
	if _nodPreview and _nodPreview.texture == null:
		_nodPreview.texture = nodViewport.get_texture()


## Adds the Status overlay (CanvasLayer > PanelContainer > VBoxContainer with
## a label, a progress bar and a preview of the shot) under nodBaker. With
## bolOwned the nodes are owned by nodBaker, so they save into its scene.
static func build_status_ui(nodBaker: Node, bolOwned: bool) -> void:
	var nodStatus := CanvasLayer.new()
	nodStatus.name = "Status"
	var nodPanel := PanelContainer.new()
	nodPanel.name = "Panel"
	nodPanel.position = Vector2(16.0, 16.0)
	var nodBox := VBoxContainer.new()
	nodBox.name = "Box"
	var nodLabel := Label.new()
	nodLabel.name = "StatusLabel"
	nodLabel.text = "Sprite baker: waiting to start"
	nodLabel.custom_minimum_size = Vector2(520.0, 0.0)
	nodLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var nodBar := ProgressBar.new()
	nodBar.name = "ProgressBar"
	nodBar.custom_minimum_size = Vector2(520.0, 20.0)
	var nodPreview := TextureRect.new()
	nodPreview.name = "Preview"
	nodPreview.custom_minimum_size = Vector2(cell_width(DEFAULT_CELL_HEIGHT) * 2.0, DEFAULT_CELL_HEIGHT * 2.0)
	nodPreview.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	nodPreview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	nodPreview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	nodPreview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	nodBaker.add_child(nodStatus)
	nodStatus.add_child(nodPanel)
	nodPanel.add_child(nodBox)
	for nodChild: Node in [nodLabel, nodBar, nodPreview]:
		nodBox.add_child(nodChild)
	if bolOwned:
		for nodOwned: Node in [nodStatus, nodPanel, nodBox, nodLabel, nodBar, nodPreview]:
			nodOwned.owner = nodBaker
	build_controls(nodBox, nodBaker if bolOwned else null)


## Adds the baker screen's controls to the top of nodBox (the Status box):
## Title, Settings (cell height and scale, with the sizes they give),
## Buttons (Import zombies, Bake zombies, Bake bosses) and SavedLabel. With nodOwner set
## they are owned by it, so they save into its scene.
static func build_controls(nodBox: Node, nodOwner: Node) -> void:
	var nodTitle := Label.new()
	nodTitle.name = "Title"
	nodTitle.text = "Zombie sprite baker"
	nodTitle.add_theme_font_size_override("font_size", 20)
	var nodSettings := GridContainer.new()
	nodSettings.name = "Settings"
	nodSettings.columns = 3
	var nodCellHeightLabel := Label.new()
	nodCellHeightLabel.name = "CellHeightLabel"
	nodCellHeightLabel.text = "Cell height"
	var nodCellHeight := SpinBox.new()
	nodCellHeight.name = "CellHeight"
	nodCellHeight.min_value = 32
	nodCellHeight.max_value = 512
	nodCellHeight.step = 2
	nodCellHeight.value = DEFAULT_CELL_HEIGHT
	nodCellHeight.suffix = "px"
	nodCellHeight.tooltip_text = "Pixels per sprite cell, top to bottom. The width follows at 2:3."
	var nodCellSize := Label.new()
	nodCellSize.name = "CellSize"
	var nodScaleLabel := Label.new()
	nodScaleLabel.name = "ScaleLabel"
	nodScaleLabel.text = "In-game scale"
	var nodScale := SpinBox.new()
	nodScale.name = "Scale"
	nodScale.min_value = 0.25
	nodScale.max_value = 4.0
	nodScale.step = 0.01
	nodScale.value = 1.0
	nodScale.tooltip_text = "How big the sprites are drawn in game, height and width together. 1 matches the 3D zombie."
	var nodWorldSize := Label.new()
	nodWorldSize.name = "WorldSize"
	for nodChild: Node in [nodCellHeightLabel, nodCellHeight, nodCellSize, nodScaleLabel, nodScale, nodWorldSize]:
		nodSettings.add_child(nodChild)
	var nodButtons := HBoxContainer.new()
	nodButtons.name = "Buttons"
	var nodImport := Button.new()
	nodImport.name = "ImportButton"
	nodImport.text = "Import zombies"
	nodImport.tooltip_text = "Turn the models in zombies/models/ into roster variants (tools/import_zombies.gd)."
	var nodBake := Button.new()
	nodBake.name = "BakeButton"
	nodBake.text = "Bake zombies"
	nodBake.tooltip_text = "Photograph every zombie model at the size above and save the sprites the game uses."
	nodButtons.add_child(nodImport)
	nodButtons.add_child(nodBake)
	var nodSaved := Label.new()
	nodSaved.name = "SavedLabel"
	nodSaved.custom_minimum_size = Vector2(520.0, 0.0)
	nodSaved.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var nodAddArray: Array[Node] = [nodTitle, nodSettings, nodButtons, nodSaved]
	for intIndex in nodAddArray.size():
		nodBox.add_child(nodAddArray[intIndex])
		nodBox.move_child(nodAddArray[intIndex], intIndex)
	if nodOwner:
		var nodOwnedArray: Array[Node] = []
		nodOwnedArray.append_array(nodAddArray)
		nodOwnedArray.append_array(nodSettings.get_children())
		nodOwnedArray.append_array(nodButtons.get_children())
		for nodOwned in nodOwnedArray:
			nodOwned.owner = nodOwner
	build_boss_controls(nodBox, nodOwner)


## Adds the boss rows (Boss cell height, Boss scale) to Settings and the
## Bake bosses button to Buttons, for a baker screen made before bosses.
static func build_boss_controls(nodBox: Node, nodOwner: Node) -> void:
	var nodSettings := nodBox.get_node_or_null("Settings")
	var nodButtons := nodBox.get_node_or_null("Buttons")
	if nodSettings == null or nodButtons == null:
		return
	var nodCellHeightLabel := Label.new()
	nodCellHeightLabel.name = "BossCellHeightLabel"
	nodCellHeightLabel.text = "Boss cell height"
	var nodCellHeight := SpinBox.new()
	nodCellHeight.name = "BossCellHeight"
	nodCellHeight.min_value = 32
	nodCellHeight.max_value = 512
	nodCellHeight.step = 2
	nodCellHeight.value = DEFAULT_BOSS_CELL_HEIGHT
	nodCellHeight.suffix = "px"
	nodCellHeight.tooltip_text = "Pixels per boss sprite cell, top to bottom. Bosses are drawn bigger, so they need more."
	var nodCellSize := Label.new()
	nodCellSize.name = "BossCellSize"
	var nodScaleLabel := Label.new()
	nodScaleLabel.name = "BossScaleLabel"
	nodScaleLabel.text = "Boss in-game scale"
	var nodScale := SpinBox.new()
	nodScale.name = "BossScale"
	nodScale.min_value = 0.25
	nodScale.max_value = 4.0
	nodScale.step = 0.01
	nodScale.value = 1.0
	nodScale.tooltip_text = "How big the boss sprites are drawn, before the horde's boss scale. 1 matches the 3D boss."
	var nodWorldSize := Label.new()
	nodWorldSize.name = "BossWorldSize"
	var nodAddArray: Array[Node] = [nodCellHeightLabel, nodCellHeight, nodCellSize, nodScaleLabel, nodScale, nodWorldSize]
	for nodChild in nodAddArray:
		nodSettings.add_child(nodChild)
	var nodBakeBosses := Button.new()
	nodBakeBosses.name = "BakeBossesButton"
	nodBakeBosses.text = "Bake bosses"
	nodBakeBosses.tooltip_text = "Photograph every boss model (zombies/models/bosses/) at the boss size and save their sprites."
	nodButtons.add_child(nodBakeBosses)
	nodAddArray.append(nodBakeBosses)
	if nodOwner:
		for nodOwned in nodAddArray:
			nodOwned.owner = nodOwner
