extends Node3D
## Horde prototype test arena.
##
## The WorldEnvironment and sun live in main.tscn so they can be edited in
## the editor. The test level, player and horde are still built in code while
## those systems are changing; the level can move into the scene once its
## layout matters.

const ARENA_HALF := 80.0
const START_ZOMBIES := 600
const PLAYER_START := Vector3(0.0, 0.2, ARENA_HALF - 8.0)
const OBJECTIVE := Vector3(0.0, 0.0, -ARENA_HALF + 8.0)

var player: Player
var horde: Horde
var hud: Label
var _fps_smooth := 60.0


func _ready() -> void:
	_setup_input()
	_ensure_environment()
	var obstacles := _build_level()

	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.global_position = PLAYER_START

	horde = Horde.new()
	horde.name = "Horde"
	horde.arena_half = ARENA_HALF
	horde.obstacles = obstacles
	horde.player = player
	horde.camera = player.camera
	horde.initial_count = START_ZOMBIES
	add_child(horde)

	_build_hud()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("horde_more"):
		horde.set_count(horde.count + 100)
	elif event.is_action_pressed("horde_less"):
		horde.set_count(horde.count - 100)
	elif event.is_action_pressed("near_cap_up"):
		horde.near_cap = mini(horde.near_cap + 8, Horde.MAX_NEAR)
	elif event.is_action_pressed("near_cap_down"):
		horde.near_cap = maxi(horde.near_cap - 8, 0)
	elif event.is_action_pressed("debug_tiers"):
		horde.set_debug_tint(not horde.debug_tint)
	elif event.is_action_pressed("toggle_vsync"):
		var off := DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if off else DisplayServer.VSYNC_DISABLED)
	elif event.is_action_pressed("toggle_hud"):
		hud.visible = not hud.visible


func _process(delta: float) -> void:
	if delta > 0.0:
		_fps_smooth = lerpf(_fps_smooth, 1.0 / delta, 0.05)
	if not hud.visible:
		return
	var s := horde.stats
	var vsync := DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	hud.text = "\n".join([
		"FPS %d  (%.1f ms)   vsync %s" % [Engine.get_frames_per_second(), 1000.0 / maxf(_fps_smooth, 1.0), "on" if vsync else "off"],
		"Zombies: %d simulated + %d far filler   (%d chasing you)" % [horde.count, Horde.FILLER_COUNT, s.chasing],
		"  3D near: %d / cap %d    flipbook mid: %d    posed triangles far: %d" % [s.near, horde.near_cap, s.mid, s.far],
		"Horde CPU: sim %.2f ms, tiers %.2f ms   flow field rebuild %.0f ms (background thread)" % [s.sim_ms, s.tier_ms, s.flow_ms],
		"Draw calls: %d   sprite atlas: %s" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), s.atlas],
		"",
		"WASD move   Shift sprint   Mouse look   Esc free mouse",
		"= / -  add or remove 100 zombies    [ / ]  3D cap -/+ 8",
		"F2 tier colours (red 3D, yellow sprites, blue far, purple filler)   V vsync   F3 hide this",
	])


func _setup_input() -> void:
	_add_keys("move_forward", [KEY_W, KEY_UP])
	_add_keys("move_back", [KEY_S, KEY_DOWN])
	_add_keys("move_left", [KEY_A, KEY_LEFT])
	_add_keys("move_right", [KEY_D, KEY_RIGHT])
	_add_keys("sprint", [KEY_SHIFT])
	_add_keys("horde_more", [KEY_EQUAL, KEY_KP_ADD])
	_add_keys("horde_less", [KEY_MINUS, KEY_KP_SUBTRACT])
	_add_keys("near_cap_up", [KEY_BRACKETRIGHT])
	_add_keys("near_cap_down", [KEY_BRACKETLEFT])
	_add_keys("debug_tiers", [KEY_F2])
	_add_keys("toggle_vsync", [KEY_V])
	_add_keys("toggle_hud", [KEY_F3])


func _add_keys(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


## Use the WorldEnvironment and sun authored in main.tscn so they can be
## tweaked in the editor. Defaults are only created if the scene lacks them.
func _ensure_environment() -> void:
	if find_children("*", "WorldEnvironment", true, false).is_empty():
		push_warning("main.tscn has no WorldEnvironment; adding the default one.")
		add_child(SceneDefaults.make_world_environment())
	if find_children("*", "DirectionalLight3D", true, false).is_empty():
		push_warning("main.tscn has no DirectionalLight3D; adding the default sun.")
		add_child(SceneDefaults.make_sun())


## A raised terrace across the route to the objective, with a staircase on
## its front and a ramp on its east end, to test the horde on uneven ground.
## The horde finds heights by raycasting the collision, so nothing here is
## special-cased: any level geometry on collision layer 1 works the same.
## Returns the footprint to keep the random boxes clear of.
func _build_terrace() -> Array[Rect2]:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.4, 0.37)
	mat.roughness = 0.9
	var top := 3.0
	# terrace block: x -35..35, z -37..-19
	_add_box(Vector3(0, top * 0.5, -28), Vector3(70, top, 18), mat, true)
	# staircase down the front, centred, 10 m wide, 9 m run
	_add_slope(Vector3(0, 0, -10), Vector3(0, top, -19), 10.0, mat, 10)
	# ramp off the east end, 8 m wide, 15 m run
	_add_slope(Vector3(50, 0, -28), Vector3(35, top, -28), 8.0, mat, 0)
	return [Rect2(-35, -37, 70, 18), Rect2(-5, -19, 10, 9), Rect2(35, -32, 15, 8)]


func _add_box(center: Vector3, size: Vector3, mat: Material, collide: bool) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if not collide:
		mi.position = center
		add_child(mi)
		return
	var body := StaticBody3D.new()
	body.position = center
	body.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


## A walkable slope from `low` (on the ground) to `high`. Collision is always
## a smooth ramp so the player and the horde move up it evenly; with
## `steps` > 0 it is drawn as a staircase over that ramp.
func _add_slope(low: Vector3, high: Vector3, width: float, mat: Material, steps: int) -> void:
	var run := high - low
	var length := run.length()
	var basis := Basis.looking_at(run.normalized(), Vector3.UP)
	var thickness := 0.4
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis, (low + high) * 0.5 - basis.y * thickness * 0.5)
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, thickness, length)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	if steps == 0:
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		mesh.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
	add_child(body)
	if steps > 0:
		var flat := Vector3(run.x, 0, run.z)
		var dir := flat.normalized()
		var depth := flat.length() / steps
		var side := Vector3.UP.cross(dir).normalized()
		for k in steps:
			var step_top := high.y * float(k + 1) / steps
			var mid := low + dir * depth * (k + 0.5)
			var size := Vector3(width, step_top, depth)
			var mesh := BoxMesh.new()
			mesh.size = size
			mesh.material = mat
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.transform = Transform3D(Basis(side, Vector3.UP, dir), Vector3(mid.x, step_top * 0.5, mid.z))
			add_child(mi)


## Ground, scattered boxes for the horde to flow around, and the objective
## beacon. Returns the boxes' XZ footprints for the flow field.
func _build_level() -> Array[Rect2]:
	var ground := StaticBody3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(800, 800)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var noise_tex := NoiseTexture2D.new()
	noise_tex.noise = noise
	noise_tex.seamless = true
	noise_tex.width = 256
	noise_tex.height = 256
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_texture = noise_tex
	ground_mat.albedo_color = Color(0.34, 0.3, 0.25)
	ground_mat.uv1_scale = Vector3(80, 80, 1)
	ground_mat.roughness = 1.0
	plane.material = ground_mat
	var ground_mesh := MeshInstance3D.new()
	ground_mesh.mesh = plane
	ground.add_child(ground_mesh)
	var ground_col := CollisionShape3D.new()
	ground_col.shape = WorldBoundaryShape3D.new()
	ground.add_child(ground_col)
	add_child(ground)

	var reserved := _build_terrace()
	var rects: Array[Rect2] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.24, 0.23, 0.25)
	box_mat.roughness = 0.85
	var start_xz := Vector2(PLAYER_START.x, PLAYER_START.z)
	var goal_xz := Vector2(OBJECTIVE.x, OBJECTIVE.z)
	var tries := 0
	while rects.size() < 40 and tries < 2000:
		tries += 1
		var size := Vector3(rng.randf_range(2.0, 9.0), rng.randf_range(1.2, 4.0), rng.randf_range(2.0, 9.0))
		var c := Vector2(rng.randf_range(-ARENA_HALF + 6.0, ARENA_HALF - 6.0), rng.randf_range(-ARENA_HALF + 6.0, ARENA_HALF - 6.0))
		var r := Rect2(c - Vector2(size.x, size.z) * 0.5, Vector2(size.x, size.z))
		if r.grow(6.0).has_point(start_xz) or r.grow(6.0).has_point(goal_xz):
			continue
		var clear := true
		for other in reserved:
			if other.grow(3.0).intersects(r):
				clear = false
		for other in rects:
			if other.grow(3.0).intersects(r):
				clear = false
				break
		if not clear:
			continue
		rects.append(r)
		var body := StaticBody3D.new()
		body.position = Vector3(c.x, size.y * 0.5, c.y)
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = box_mat
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		add_child(body)

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(1.0, 0.5, 0.15)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(1.0, 0.45, 0.1)
	beacon_mat.emission_energy_multiplier = 4.0
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.4
	cyl.bottom_radius = 0.8
	cyl.height = 24.0
	cyl.material = beacon_mat
	var beacon := MeshInstance3D.new()
	beacon.mesh = cyl
	beacon.position = OBJECTIVE + Vector3(0, 12, 0)
	add_child(beacon)
	var glow := OmniLight3D.new()
	glow.position = OBJECTIVE + Vector3(0, 3, 0)
	glow.light_color = Color(1.0, 0.5, 0.2)
	glow.light_energy = 3.0
	glow.omni_range = 18.0
	add_child(glow)
	return rects


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 15)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 5)
	layer.add_child(hud)
