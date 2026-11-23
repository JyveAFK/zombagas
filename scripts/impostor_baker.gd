class_name ImpostorBaker
extends Node
## Photographs ZombieModel into a flipbook atlas when the game starts.
##
## Rows are view angles around the zombie (DIRECTIONS), columns are walk-cycle
## frames (FRAMES). The mid-distance billboards pick a row from the angle
## between the zombie's heading and the camera, and a column from its walk
## phase, so a sprite zombie turns and strides like the 3D one it replaces.
## One extra row (FAR_POSE_ROW) holds FAR_POSES static poses facing the
## camera with arms reaching, which the far triangles show.
##
## Baking at runtime means there are no sprite files to keep in sync with the
## model. When real art arrives, the same layout can be baked once in the
## editor and saved as a texture instead.

signal baked(texture: Texture2D)

const FRAMES := 8
const DIRECTIONS := 8
const CELL := 128
## Metres covered by one atlas cell. The billboard quad uses the same size.
const WORLD_SIZE := 2.0
const FAR_POSE_ROW := DIRECTIONS
const FAR_POSES := 4
const ROWS := DIRECTIONS + 1
## Small turns either side of facing the camera, so arms reaching forward
## aren't hidden behind the body.
const FAR_POSE_TURN := [-0.6, -0.35, 0.35, 0.6]

var texture: Texture2D
var failed := false


func bake() -> void:
	if DisplayServer.get_name() == "headless":
		failed = true
		baked.emit(null)
		return

	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_color = Color(1.0, 0.85, 0.7)
	vp.add_child(sun)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = WORLD_SIZE
	cam.near = 0.1
	cam.far = 20.0
	cam.position = Vector3(0, WORLD_SIZE * 0.5, 5.0)
	vp.add_child(cam)
	cam.current = true

	var model := ZombieModel.new()
	vp.add_child(model)

	var atlas := Image.create(CELL * FRAMES, CELL * ROWS, false, Image.FORMAT_RGBA8)
	await RenderingServer.frame_post_draw
	for d in DIRECTIONS:
		# Row d = the zombie turned d/DIRECTIONS of a full turn away from the
		# camera's view (row 0 shows its back).
		model.rotation.y = d * TAU / DIRECTIONS
		for f in FRAMES:
			model.set_pose(float(f) / FRAMES)
			# two frames so the pose change is surely in the captured image
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			if img == null or img.is_empty():
				failed = true
				vp.queue_free()
				baked.emit(null)
				return
			img.convert(Image.FORMAT_RGBA8)
			atlas.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(f * CELL, d * CELL))
	for v in FAR_POSES:
		# rotation PI faces the camera
		model.rotation.y = PI + FAR_POSE_TURN[v]
		model.set_far_pose(v)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		if img == null or img.is_empty():
			failed = true
			vp.queue_free()
			baked.emit(null)
			return
		img.convert(Image.FORMAT_RGBA8)
		atlas.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(v * CELL, FAR_POSE_ROW * CELL))
	vp.queue_free()
	atlas.generate_mipmaps()
	texture = ImageTexture.create_from_image(atlas)
	baked.emit(texture)
