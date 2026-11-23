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

@export var roster: ZombieRoster = preload("res://zombies/zombie_roster.tres")
## Compress the sheets to S3TC: colour as DXT5, normals as DXT1.
@export var compress := true

@onready var viewport: SubViewport = $SubViewport
@onready var camera: Camera3D = $SubViewport/Camera3D
@onready var zombie: Zombie = $SubViewport/Zombie

var _bake_mat: ShaderMaterial


func _ready() -> void:
	viewport.size = Vector2i(CELL_W, CELL_H)
	camera.size = WORLD_H
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.position = Vector3(0.0, WORLD_H * 0.5, 5.0)
	if get_tree().current_scene == self:
		# Run on its own: bake, save, quit.
		var result: SpriteBake = await bake()
		if result:
			DirAccess.make_dir_recursive_absolute(BAKED_PATH.get_base_dir())
			var err := ResourceSaver.save(result, BAKED_PATH)
			print("Baked %d zombie models to %s (%d KB): %s" % [
				result.layers.size(), BAKED_PATH, result.size_bytes() / 1024, error_string(err)])
		get_tree().quit()


## True if `bake_res` was made for this roster with the current layout.
static func matches(bake_res: SpriteBake, p_roster: ZombieRoster) -> bool:
	if bake_res == null or p_roster == null:
		return false
	var n := p_roster.appearance_count()
	if bake_res.layers.size() != n or bake_res.normal_layers.size() != n or n == 0:
		return false
	var img := bake_res.layers[0]
	return img.get_width() == CELL_W * COLS and img.get_height() == CELL_H * ROWS


## Photograph every model. Returns null when nothing can be rendered
## (headless runs) or the roster is empty.
func bake() -> SpriteBake:
	if DisplayServer.get_name() == "headless" or roster == null or roster.variants.is_empty():
		baked.emit(null)
		return null

	_bake_mat = ShaderMaterial.new()
	_bake_mat.shader = BAKE_SHADER
	var result := SpriteBake.new()
	await RenderingServer.frame_post_draw
	if not await _calibrate():
		baked.emit(null)
		return null
	for model in roster.appearance_count():
		zombie.set_appearance(roster, model)
		zombie.set_body_scale(1.0)
		_copy_material_params(roster.material_of(model))
		zombie.body.material_override = _bake_mat
		var albedo := Image.create(CELL_W * COLS, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
		var normal := Image.create(CELL_W * COLS, CELL_H * ROWS, false, Image.FORMAT_RGBA8)
		var shots := []  # [cell, rotation, animation, t01]
		for f in FRAMES:
			var t := float(f) / FRAMES
			shots.append([Vector2i(f, 0), PI, zombie.walk_animation, t])
			shots.append([Vector2i(f, 1), PI + OFF_ANGLE, zombie.walk_animation, t])
		shots.append([SIDE_CELL, PI + PI * 0.5, zombie.walk_animation, 0.0])
		shots.append([REAR_CELL, 0.0, zombie.walk_animation, 0.0])
		for p in FAR_POSES:
			shots.append([FAR_POSE_CELL + Vector2i(p, 0), PI + FAR_POSE_TURN[p],
					zombie.far_pose_animation, float(p) / FAR_POSES])
		for s in shots:
			zombie.rotation.y = s[1]
			zombie.pose(s[2], s[3])
			for pass_i in 2:
				_bake_mat.set_shader_parameter("normal_pass", pass_i == 1)
				if not await _capture(albedo if pass_i == 0 else normal, s[0]):
					baked.emit(null)
					return null
		_move_groups_to_alpha(albedo, normal)
		albedo.generate_mipmaps()
		normal.convert(Image.FORMAT_RGB8)  # no alpha, so it compresses to DXT1
		normal.generate_mipmaps()
		result.layers.append(albedo)
		result.normal_layers.append(normal)

	if compress:
		var ok := true
		for list in [result.layers, result.normal_layers]:
			for img: Image in list:
				if img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB if list == result.layers else Image.COMPRESS_SOURCE_GENERIC) != OK:
					ok = false
		if not ok:
			push_warning("SpriteBaker: compression failed; keeping uncompressed sheets.")

	baked.emit(result)
	return result


## The normal pass wrote the tint group into blue (group / 3). Move it into
## the colour sheet's alpha and clear blue so the normals compress cleanly.
func _move_groups_to_alpha(albedo: Image, normal: Image) -> void:
	for y in albedo.get_height():
		for x in albedo.get_width():
			var c := albedo.get_pixel(x, y)
			var n := normal.get_pixel(x, y)
			if c.a >= 0.5:
				c.a = GROUP_ALPHA + roundf(n.b * 3.0) * GROUP_ALPHA_STEP
			else:
				c.a = 0.0
			albedo.set_pixel(x, y, c)
			normal.set_pixel(x, y, Color(n.r, n.g, 0.0, n.a))


## The bake shader needs the body material's texture and tint groups.
func _copy_material_params(mat: Material) -> void:
	var tex: Texture2D
	if mat is ShaderMaterial:
		tex = mat.get_shader_parameter("albedo_texture")
		for p in ["tint_ids", "tint_group_count", "tint_base", "tint_colors", "tint_color_count", "tint_variation"]:
			var v = mat.get_shader_parameter(p)
			if v != null:
				_bake_mat.set_shader_parameter(p, v)
	elif mat is BaseMaterial3D:
		tex = mat.albedo_texture
	_bake_mat.set_shader_parameter("albedo_texture", tex)


## Draw a flat card facing the camera in the normal pass: its normal should
## read back as 0.5. If it doesn't, this renderer doesn't convert the output
## to sRGB, so switch the encoding off.
func _calibrate() -> bool:
	var card := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(WORLD_W * 2.0, WORLD_H * 2.0)
	card.mesh = quad
	card.position = Vector3(0.0, WORLD_H * 0.5, 0.0)
	card.material_override = _bake_mat
	viewport.add_child(card)
	zombie.visible = false
	_bake_mat.set_shader_parameter("normal_pass", true)
	_bake_mat.set_shader_parameter("output_to_srgb", true)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := viewport.get_texture().get_image()
	card.queue_free()
	zombie.visible = true
	if img == null or img.is_empty():
		return false
	var r := img.get_pixel(CELL_W / 2, CELL_H / 2).r
	_bake_mat.set_shader_parameter("output_to_srgb", absf(r - 0.5) < 0.1)
	return true


func _capture(atlas: Image, cell: Vector2i) -> bool:
	# two frames so the new pose is surely in the captured image
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := viewport.get_texture().get_image()
	if img == null or img.is_empty():
		return false
	img.convert(Image.FORMAT_RGBA8)
	atlas.blit_rect(img, Rect2i(0, 0, CELL_W, CELL_H), cell * Vector2i(CELL_W, CELL_H))
	return true
