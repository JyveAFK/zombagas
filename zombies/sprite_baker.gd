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
## compression). Each sheet is COLS x ROWS cells of CELL_W x CELL_H pixels:
##   row 0: front walk cycle (FRAMES cells), side view, rear view
##   row 1: off-angle walk cycle (FRAMES cells), FAR_POSES reaching poses
## The off-angle and side views are mirrored in the shader for the other side.
##
## Run this scene on its own (F6 in the editor) to bake and save to
## BAKED_PATH; do that whenever you add or change a model. If no saved bake
## matches the roster, the horde bakes in memory at startup instead.

signal baked(result: SpriteBake)

const FRAMES := 8
const FAR_POSES := 2
const COLS := FRAMES + 2
const ROWS := 2
const SIDE_CELL := Vector2i(FRAMES, 0)
const REAR_CELL := Vector2i(FRAMES + 1, 0)
const FAR_POSE_CELL := Vector2i(FRAMES, 1)
const CELL_W := 64
const CELL_H := 96
## Metres covered by one cell. The billboards use the same size.
const WORLD_H := 2.0
const WORLD_W := WORLD_H * CELL_W / CELL_H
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
## Compress the sheets to S3TC: colour as DXT5, normals as DXT1.
@export var bolCompress := true

@onready var nodViewport: SubViewport = $SubViewport
@onready var nodCamera: Camera3D = $SubViewport/Camera3D
@onready var nodZombie: Zombie = $SubViewport/Zombie

var _resBakeMaterial: ShaderMaterial


func _ready() -> void:
	nodViewport.size = Vector2i(CELL_W, CELL_H)
	nodCamera.size = WORLD_H
	nodCamera.keep_aspect = Camera3D.KEEP_HEIGHT
	nodCamera.position = Vector3(0.0, WORLD_H * 0.5, 5.0)
	if get_tree().current_scene == self:
		# Run on its own: bake, save, quit.
		var resResult: SpriteBake = await bake()
		if resResult:
			DirAccess.make_dir_recursive_absolute(BAKED_PATH.get_base_dir())
			var intError := ResourceSaver.save(resResult, BAKED_PATH)
			print("Baked %d zombie models to %s (%.0f KB): %s" % [
				resResult.resLayerArray.size(), BAKED_PATH, resResult.size_bytes() / 1024.0, error_string(intError)])
		get_tree().quit()


## True if `bake_res` was made for this roster with the current layout.
static func matches(resBake: SpriteBake, resRosterIn: ZombieRoster) -> bool:
	if resBake == null or resRosterIn == null:
		return false
	var intCount := resRosterIn.appearance_count()
	if resBake.resLayerArray.size() != intCount or resBake.resNormalLayerArray.size() != intCount or intCount == 0:
		return false
	var resImage := resBake.resLayerArray[0]
	return resImage.get_width() == CELL_W * COLS and resImage.get_height() == CELL_H * ROWS


## Photograph every model. Returns null when nothing can be rendered
## (headless runs) or the roster is empty.
func bake() -> SpriteBake:
	if DisplayServer.get_name() == "headless" or resRoster == null or resRoster.resVariantArray.is_empty():
		baked.emit(null)
		return null

	_resBakeMaterial = ShaderMaterial.new()
	_resBakeMaterial.shader = BAKE_SHADER
	var resResult := SpriteBake.new()
	await RenderingServer.frame_post_draw
	if not await _calibrate():
		baked.emit(null)
		return null
	for intModel in resRoster.appearance_count():
		nodZombie.set_appearance(resRoster, intModel)
		nodZombie.set_body_scale(1.0)
		_copy_material_params(resRoster.material_of(intModel))
		nodZombie.nodBody.material_override = _resBakeMaterial
		var resAlbedo := Image.create(CELL_W * COLS, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
		var resNormal := Image.create(CELL_W * COLS, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
		var objShotArray := []  # [cell, rotation, animation, t01]
		for intFrame in FRAMES:
			var fltT := float(intFrame) / FRAMES
			objShotArray.append([Vector2i(intFrame, 0), PI, nodZombie.strWalkAnimation, fltT])
			objShotArray.append([Vector2i(intFrame, 1), PI + OFF_ANGLE, nodZombie.strWalkAnimation, fltT])
		objShotArray.append([SIDE_CELL, PI + PI * 0.5, nodZombie.strWalkAnimation, 0.0])
		objShotArray.append([REAR_CELL, 0.0, nodZombie.strWalkAnimation, 0.0])
		for intPose in FAR_POSES:
			objShotArray.append([FAR_POSE_CELL + Vector2i(intPose, 0), PI + FAR_POSE_TURN[intPose],
					nodZombie.strFarPoseAnimation, float(intPose) / FAR_POSES])
		for objShot in objShotArray:
			nodZombie.rotation.y = objShot[1]
			nodZombie.pose(objShot[2], objShot[3])
			for intPass in 2:
				_resBakeMaterial.set_shader_parameter("normal_pass", intPass == 1)
				if not await _capture(resAlbedo if intPass == 0 else resNormal, objShot[0]):
					baked.emit(null)
					return null
		_move_groups_to_alpha(resAlbedo, resNormal)
		resAlbedo.generate_mipmaps()
		resNormal.convert(Image.FORMAT_RGB8)  # no alpha, so it compresses to DXT1
		resNormal.generate_mipmaps()
		resResult.resLayerArray.append(resAlbedo)
		resResult.resNormalLayerArray.append(resNormal)

	if bolCompress:
		var bolOk := true
		for resListArray in [resResult.resLayerArray, resResult.resNormalLayerArray]:
			for resImage: Image in resListArray:
				if resImage.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB if resListArray == resResult.resLayerArray else Image.COMPRESS_SOURCE_GENERIC) != OK:
					bolOk = false
		if not bolOk:
			push_warning("SpriteBaker: compression failed; keeping uncompressed sheets.")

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
	resQuad.size = Vector2(WORLD_W * 2.0, WORLD_H * 2.0)
	nodCard.mesh = resQuad
	nodCard.position = Vector3(0.0, WORLD_H * 0.5, 0.0)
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
	@warning_ignore("integer_division")
	var fltRed := resImage.get_pixel(CELL_W / 2, CELL_H / 2).r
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
	resAtlas.blit_rect(resImage, Rect2i(0, 0, CELL_W, CELL_H), objCell * Vector2i(CELL_W, CELL_H))
	return true
