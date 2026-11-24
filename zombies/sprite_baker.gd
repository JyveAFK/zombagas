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
## tall and cell_width() wide (2:3, width:height):
##   row 0: front walk cycle (FRAMES cells), side view, rear view
##   row 1: off-angle walk cycle (FRAMES cells), FAR_POSES reaching poses
## The off-angle and side views are mirrored in the shader for the other side.
##
## Run this scene on its own (F6 in the editor) to bake and save to
## BAKED_PATH; do that whenever you add or change a model, or change the
## Sprite size settings on this node in the Inspector (resolution and in-game
## scale). Those settings are saved in the bake, and the horde sizes its
## billboards and far triangles from it. If no saved bake
## matches the roster, the horde bakes in memory at startup instead.
##
## While it works, the Status overlay (a CanvasLayer in the scene, so its look
## can be edited) shows the model, view and pass being captured, a progress
## bar, and a preview of the latest shot. The same lines go to the Output
## panel. When run on its own it ends on "Done", with the window left open
## until you close it (or set bolQuitWhenDone).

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
const BAKE_SHADER := preload("res://shaders/zombie_bake.gdshader")

@export var resRoster: ZombieRoster = preload("res://zombies/zombie_roster.tres")

@export_group("Sprite size")
## Pixels per sprite cell, top to bottom. The width follows at 2:3 (96 gives
## 64 x 96). Higher is sharper up close but costs memory (each sheet is
## 10 x 2 cells, per model, colour and normals).
@export_range(32, 512, 1, "suffix:px") var intCellHeight := DEFAULT_CELL_HEIGHT
## How big the sprites are drawn in game, height and width together: 1 is the
## same size as the 3D zombie, 1.1 is 10% bigger. Doesn't change the
## pictures, only how large the billboards and far triangles are.
@export_range(0.25, 4.0, 0.01) var fltSpriteScale := 1.0

@export_group("")
## Compress the sheets to S3TC: colour as DXT5, normals as DXT1.
@export var bolCompress := true
## Close the window as soon as a stand-alone bake has been saved.
@export var bolQuitWhenDone := false

@onready var nodViewport: SubViewport = $SubViewport
@onready var nodCamera: Camera3D = $SubViewport/Camera3D
@onready var nodZombie: Zombie = $SubViewport/Zombie

var _resBakeMaterial: ShaderMaterial
var _nodStatusLabel: Label
var _nodProgressBar: ProgressBar
var _nodPreview: TextureRect
var _fltLastPrinted := -1.0


var _intCellW := 64
var _intCellH := DEFAULT_CELL_HEIGHT


func _ready() -> void:
	_intCellH = intCellHeight
	_intCellW = cell_width(intCellHeight)
	nodViewport.size = Vector2i(_intCellW, _intCellH)
	nodCamera.size = CAPTURE_H
	nodCamera.keep_aspect = Camera3D.KEEP_HEIGHT
	nodCamera.position = Vector3(0.0, CAPTURE_H * 0.5, 5.0)
	_setup_status()
	if get_tree().current_scene == self:
		# Run on its own: bake, save, then say so.
		var resResult: SpriteBake = await bake()
		if resResult:
			_set_status("Saving to %s ..." % BAKED_PATH, 1.0)
			await RenderingServer.frame_post_draw
			DirAccess.make_dir_recursive_absolute(BAKED_PATH.get_base_dir())
			var intError := ResourceSaver.save(resResult, BAKED_PATH)
			if intError == OK:
				_set_status("Done. Baked %d zombie model(s) and saved them to %s (%.0f KB).\nYou can close this window." % [
					resResult.resLayerArray.size(), BAKED_PATH, resResult.size_bytes() / 1024.0], 1.0)
			else:
				_set_status("FAILED to save %s: %s" % [BAKED_PATH, error_string(intError)], 1.0)
		if bolQuitWhenDone or DisplayServer.get_name() == "headless":
			get_tree().quit()
		elif get_window():
			get_window().title = "Sprite baker: finished"


## Cell width in pixels for a cell intHeight pixels tall.
static func cell_width(intHeight: int) -> int:
	return maxi(roundi(intHeight * CELL_ASPECT), 1)


## True if resBake was made for this roster with the current layout and the
## Sprite size settings saved on sprite_baker.tscn.
static func matches(resBake: SpriteBake, resRosterIn: ZombieRoster) -> bool:
	if resBake == null or resRosterIn == null:
		return false
	var intCount := resRosterIn.appearance_count()
	if resBake.resLayerArray.size() != intCount or resBake.resNormalLayerArray.size() != intCount or intCount == 0:
		return false
	var resImage := resBake.resLayerArray[0]
	if resImage.get_width() != resBake.intCellWidth * COLS or resImage.get_height() != resBake.intCellHeight * ROWS:
		return false
	var dicSettings := scene_settings()
	return resBake.intCellHeight == dicSettings.intCellHeight \
			and is_equal_approx(resBake.fltSpriteHeight, CAPTURE_H * dicSettings.fltSpriteScale)


## The Sprite size settings saved on sprite_baker.tscn (or the defaults),
## read without instancing the scene.
static func scene_settings() -> Dictionary:
	var dicSettings := {"intCellHeight": DEFAULT_CELL_HEIGHT, "fltSpriteScale": 1.0}
	var resScene := load("res://zombies/sprite_baker.tscn") as PackedScene
	if resScene == null:
		return dicSettings
	var objState := resScene.get_state()
	for intProperty in objState.get_node_property_count(0):
		var strName := objState.get_node_property_name(0, intProperty)
		if dicSettings.has(strName):
			dicSettings[strName] = objState.get_node_property_value(0, intProperty)
	return dicSettings


## Photograph every model. Returns null when nothing can be rendered
## (headless runs) or the roster is empty.
func bake() -> SpriteBake:
	if DisplayServer.get_name() == "headless":
		_set_status("Can't bake sprites in a headless run: nothing is rendered.", 0.0)
		baked.emit(null)
		return null
	if resRoster == null or resRoster.resVariantArray.is_empty():
		_set_status("Nothing to bake: the roster has no zombie models. Run tools/import_zombies.gd first.", 0.0)
		baked.emit(null)
		return null

	_resBakeMaterial = ShaderMaterial.new()
	_resBakeMaterial.shader = BAKE_SHADER
	var resResult := SpriteBake.new()
	resResult.intCellWidth = _intCellW
	resResult.intCellHeight = _intCellH
	resResult.fltSpriteHeight = CAPTURE_H * fltSpriteScale
	resResult.fltSpriteWidth = resResult.fltSpriteHeight * _intCellW / _intCellH
	var intModelCount := resRoster.appearance_count()
	_set_status("Starting sprite bake: %d model(s) ..." % intModelCount, 0.0)
	await RenderingServer.frame_post_draw
	if not await _calibrate():
		_set_status("FAILED: the viewport returned no image while calibrating.", 0.0)
		baked.emit(null)
		return null
	# Captures are most of the work; compression gets the last part of the bar.
	var fltCaptureShare := 0.9 if bolCompress else 1.0
	for intModel in intModelCount:
		var strModelName := _model_name(intModel)
		nodZombie.set_appearance(resRoster, intModel)
		nodZombie.set_body_scale(1.0)
		_copy_material_params(resRoster.material_of(intModel))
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
				if not await _capture(resAlbedo if intPass == 0 else resNormal, objShot[0]):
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
	resQuad.size = Vector2(CAPTURE_H * 2.0, CAPTURE_H * 2.0)
	nodCard.mesh = resQuad
	nodCard.position = Vector3(0.0, CAPTURE_H * 0.5, 0.0)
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
	var vc2Centre := Vector2i(floori(_intCellW * 0.5), floori(_intCellH * 0.5))
	var fltRed := resImage.get_pixel(vc2Centre.x, vc2Centre.y).r
	_resBakeMaterial.set_shader_parameter("output_to_srgb", absf(fltRed - 0.5) < 0.1)
	return true


func _capture(resAtlas: Image, objCell: Vector2i) -> bool:
	# two frames so the new pose is surely in the captured image
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var resImage := nodViewport.get_texture().get_image()
	if resImage == null or resImage.is_empty():
		return false
	resImage.convert(Image.FORMAT_RGBA8)
	resAtlas.blit_rect(resImage, Rect2i(0, 0, _intCellW, _intCellH), objCell * Vector2i(_intCellW, _intCellH))
	return true


func _model_name(intModel: int) -> String:
	var resVariant := resRoster.variant_of(intModel)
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
