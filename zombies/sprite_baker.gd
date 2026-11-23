class_name SpriteBaker
extends Node
## Bakes every zombie variant into sprites for the distant tiers.
##
## Scene: zombies/sprite_baker.tscn. It holds a SubViewport with a
## transparent background, its own WorldEnvironment and Sun (edit those to
## change how the sprites are lit), an orthographic Camera3D, and one
## instance of zombie.tscn that gets photographed.
##
## Output is a Texture2DArray with one layer per look in the roster (each
## model in each material, see ZombieRoster). Each layer is a
## grid of CELL-pixel cells:
##   rows 0..DIRECTIONS-1  walk cycle (FRAMES columns) seen from each angle,
##                         row 0 = zombie's back to the camera
##   row FAR_POSE_ROW      FAR_POSES reaching poses facing the camera,
##                         used by the far triangles
##
## Run this scene on its own (F6 in the editor) to bake and save to
## BAKED_PATH; do that whenever you add or change a model. If no saved bake
## matches the roster, the horde bakes in memory at startup instead.

signal baked(texture: Texture2DArray)

const FRAMES := 8
const DIRECTIONS := 8
const FAR_POSES := 4
const FAR_POSE_ROW := DIRECTIONS
const ROWS := DIRECTIONS + 1
const CELL := 128
## Metres covered by one cell. The billboards use the same size.
const WORLD_SIZE := 2.0
## Small turns either side of facing the camera, so reaching arms aren't
## hidden behind the body.
const FAR_POSE_TURN := [-0.6, -0.35, 0.35, 0.6]
const BAKED_PATH := "res://zombies/baked/zombie_sprites.res"

@export var roster: ZombieRoster = preload("res://zombies/zombie_roster.tres")
## Compress layers to S3TC (DXT5): each look takes ~1.6 MB of video memory
## instead of ~6 MB, which matters at 20 models x 3 textures.
@export var compress := true

## The images from the last bake (compressed if `compress` worked).
var last_layers: Array[Image] = []

@onready var viewport: SubViewport = $SubViewport
@onready var camera: Camera3D = $SubViewport/Camera3D
@onready var zombie: Zombie = $SubViewport/Zombie


func _ready() -> void:
	viewport.size = Vector2i(CELL, CELL)
	camera.size = WORLD_SIZE
	camera.position = Vector3(0.0, WORLD_SIZE * 0.5, 5.0)
	if get_tree().current_scene == self:
		# Run on its own: bake, save, quit.
		var tex: Texture2DArray = await bake()
		if tex:
			var saved := SpriteBake.new()
			saved.layers = last_layers
			DirAccess.make_dir_recursive_absolute(BAKED_PATH.get_base_dir())
			var err := ResourceSaver.save(saved, BAKED_PATH)
			print("Baked %d zombie looks to %s: %s" % [tex.get_layers(), BAKED_PATH, error_string(err)])
		get_tree().quit()


## True if `bake` was made for this roster with the current layout.
static func matches(bake_res: SpriteBake, p_roster: ZombieRoster) -> bool:
	if bake_res == null or p_roster == null or bake_res.layers.size() != p_roster.appearance_count():
		return false
	var img := bake_res.layers[0]
	return img.get_width() == CELL * FRAMES and img.get_height() == CELL * ROWS


## Photograph every variant. Returns null when nothing can be rendered
## (headless runs) or the roster is empty.
func bake() -> Texture2DArray:
	if DisplayServer.get_name() == "headless" or roster == null or roster.variants.is_empty():
		baked.emit(null)
		return null

	var layers: Array[Image] = []
	await RenderingServer.frame_post_draw
	for appearance in roster.appearance_count():
		zombie.set_appearance(roster, appearance)
		zombie.set_body_scale(1.0)
		var atlas := Image.create(CELL * FRAMES, CELL * ROWS, false, Image.FORMAT_RGBA8)
		for d in DIRECTIONS:
			# Row d: the zombie turned d/DIRECTIONS of a turn from facing away.
			zombie.rotation.y = d * TAU / DIRECTIONS
			for f in FRAMES:
				zombie.set_walk_phase(float(f) / FRAMES)
				if not await _capture(atlas, Vector2i(f, d)):
					baked.emit(null)
					return null
		for p in FAR_POSES:
			zombie.rotation.y = PI + FAR_POSE_TURN[p]  # PI faces the camera
			zombie.pose(zombie.far_pose_animation, float(p) / FAR_POSES)
			if not await _capture(atlas, Vector2i(p, FAR_POSE_ROW)):
				baked.emit(null)
				return null
		atlas.generate_mipmaps()
		layers.append(atlas)

	if compress:
		var compressed: Array[Image] = []
		for img in layers:
			var c := img.duplicate() as Image
			if c.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB) != OK:
				compressed.clear()
				break
			compressed.append(c)
		if not compressed.is_empty():
			layers = compressed

	last_layers = layers
	var tex := Texture2DArray.new()
	if tex.create_from_images(layers) != OK:
		push_error("SpriteBaker: could not build the sprite texture array.")
		baked.emit(null)
		return null
	baked.emit(tex)
	return tex


func _capture(atlas: Image, cell: Vector2i) -> bool:
	# two frames so the new pose is surely in the captured image
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := viewport.get_texture().get_image()
	if img == null or img.is_empty():
		return false
	img.convert(Image.FORMAT_RGBA8)
	atlas.blit_rect(img, Rect2i(0, 0, CELL, CELL), cell * CELL)
	return true
