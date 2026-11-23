extends Node3D
## Horde prototype test arena.
##
## The WorldEnvironment, sun and player (player/player.tscn) live in
## main.tscn so they can be edited in the editor. The test level, player and horde are still built in code while
## those systems are changing; the level can move into the scene once its
## layout matters.

const ARENA_HALF := 80.0
const START_ZOMBIES := 600
const PLAYER_START := Vector3(0.0, 0.2, ARENA_HALF - 8.0)
const OBJECTIVE := Vector3(0.0, 0.0, -ARENA_HALF + 8.0)
const PLAYER_SCENE := preload("res://player/player.tscn")

var nodPlayer: Player
var nodHorde: Horde
var nodHud: Label
var _fltFpsSmooth := 60.0


func _ready() -> void:
	_setup_input()
	_ensure_environment()
	var objObstacleArray := _build_level()

	nodPlayer = get_node_or_null("Player") as Player
	if nodPlayer == null:
		push_warning("main.tscn has no Player; adding player/player.tscn at the start.")
		nodPlayer = PLAYER_SCENE.instantiate() as Player
		nodPlayer.name = "Player"
		add_child(nodPlayer)
		nodPlayer.global_position = PLAYER_START
		nodPlayer.reset_physics_interpolation()  # a teleport, not movement to smooth

	nodHorde = Horde.new()
	nodHorde.name = "Horde"
	nodHorde.fltArenaHalf = ARENA_HALF
	nodHorde.objObstacleArray = objObstacleArray
	nodHorde.nodPlayer = nodPlayer
	nodHorde.nodCamera = nodPlayer.nodCamera
	nodHorde.intInitialCount = START_ZOMBIES
	add_child(nodHorde)
	nodPlayer.nodHorde = nodHorde

	_build_hud()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(objEvent: InputEvent) -> void:
	if objEvent.is_action_pressed("horde_more"):
		nodHorde.set_count(nodHorde.intCount + 100)
	elif objEvent.is_action_pressed("horde_less"):
		nodHorde.set_count(nodHorde.intCount - 100)
	elif objEvent.is_action_pressed("near_cap_up"):
		nodHorde.intNearCap = mini(nodHorde.intNearCap + 8, Horde.MAX_NEAR)
	elif objEvent.is_action_pressed("near_cap_down"):
		nodHorde.intNearCap = maxi(nodHorde.intNearCap - 8, 0)
	elif objEvent.is_action_pressed("debug_tiers"):
		nodHorde.set_debug_tint(not nodHorde.bolDebugTint)
	elif objEvent.is_action_pressed("toggle_vsync"):
		var bolOff := DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bolOff else DisplayServer.VSYNC_DISABLED)
	elif objEvent.is_action_pressed("toggle_hud"):
		nodHud.visible = not nodHud.visible


func _process(fltDelta: float) -> void:
	if fltDelta > 0.0:
		_fltFpsSmooth = lerpf(_fltFpsSmooth, 1.0 / fltDelta, 0.05)
	if not nodHud.visible:
		return
	var dicStats := nodHorde.dicStats
	var bolVsync := DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	nodHud.text = "\n".join([
		"FPS %d  (%.1f ms)   vsync %s" % [Engine.get_frames_per_second(), 1000.0 / maxf(_fltFpsSmooth, 1.0), "on" if bolVsync else "off"],
		"Zombies: %d simulated + %d far filler   (%d chasing you)" % [nodHorde.intCount, Horde.FILLER_COUNT, dicStats.chasing],
		"  3D near: %d / cap %d    flipbook mid: %d    posed triangles far: %d" % [dicStats.near, nodHorde.intNearCap, dicStats.mid, dicStats.far],
		"Fight: %d swings, %d hits, %d kills   knocked/down now: %d   grabbing you: %d%s" % [
			nodPlayer.intSwings, nodPlayer.intHitsLanded, dicStats.kills, dicStats.knocked, dicStats.grabbing,
			"   CHARGE %d%%" % roundi(nodPlayer.charge_shown() * 100.0) if nodPlayer.charge_shown() >= 0.0 else ""],
		"Horde CPU: sim %.2f ms, tiers %.2f ms   flow field rebuild %.0f ms (background thread)" % [dicStats.sim_ms, dicStats.tier_ms, dicStats.flow_ms],
		"Draw calls: %d   sprite atlas: %s" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), dicStats.atlas],
		"",
		"WASD move   Shift sprint   Mouse look   Esc free mouse",
		"Left mouse: tap to swing (keep tapping for back-and-forth), hold to charge a heavy swing,",
		"   tap again just after a strong charged swing to shoulder barge",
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
	if not InputMap.has_action("attack"):
		InputMap.add_action("attack")
		var objClick := InputEventMouseButton.new()
		objClick.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", objClick)


func _add_keys(strAction: StringName, intKeyArray: Array) -> void:
	if not InputMap.has_action(strAction):
		InputMap.add_action(strAction)
	for intKey in intKeyArray:
		var objEvent := InputEventKey.new()
		objEvent.physical_keycode = intKey
		InputMap.action_add_event(strAction, objEvent)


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
	var resMaterial := StandardMaterial3D.new()
	resMaterial.albedo_color = Color(0.42, 0.4, 0.37)
	resMaterial.roughness = 0.9
	var fltTop := 3.0
	# terrace block: x -35..35, z -37..-19
	_add_box(Vector3(0, fltTop * 0.5, -28), Vector3(70, fltTop, 18), resMaterial, true)
	# staircase down the front, centred, 10 m wide, 9 m run
	_add_slope(Vector3(0, 0, -10), Vector3(0, fltTop, -19), 10.0, resMaterial, 10)
	# ramp off the east end, 8 m wide, 15 m run
	_add_slope(Vector3(50, 0, -28), Vector3(35, fltTop, -28), 8.0, resMaterial, 0)
	return [Rect2(-35, -37, 70, 18), Rect2(-5, -19, 10, 9), Rect2(35, -32, 15, 8)]


func _add_box(vc3Center: Vector3, vc3Size: Vector3, resMaterial: Material, bolCollide: bool) -> void:
	var resMesh := BoxMesh.new()
	resMesh.size = vc3Size
	resMesh.material = resMaterial
	var nodMesh := MeshInstance3D.new()
	nodMesh.mesh = resMesh
	if not bolCollide:
		nodMesh.position = vc3Center
		add_child(nodMesh)
		return
	var nodBody := StaticBody3D.new()
	nodBody.position = vc3Center
	nodBody.add_child(nodMesh)
	var resShape := BoxShape3D.new()
	resShape.size = vc3Size
	var nodCollision := CollisionShape3D.new()
	nodCollision.shape = resShape
	nodBody.add_child(nodCollision)
	add_child(nodBody)


## A walkable slope from `low` (on the ground) to `high`. Collision is always
## a smooth ramp so the player and the horde move up it evenly; with
## `steps` > 0 it is drawn as a staircase over that ramp.
func _add_slope(vc3Low: Vector3, vc3High: Vector3, fltWidth: float, resMaterial: Material, intSteps: int) -> void:
	var vc3Run := vc3High - vc3Low
	var fltLength := vc3Run.length()
	var trnBasis := Basis.looking_at(vc3Run.normalized(), Vector3.UP)
	var fltThickness := 0.4
	var nodBody := StaticBody3D.new()
	nodBody.transform = Transform3D(trnBasis, (vc3Low + vc3High) * 0.5 - trnBasis.y * fltThickness * 0.5)
	var resShape := BoxShape3D.new()
	resShape.size = Vector3(fltWidth, fltThickness, fltLength)
	var nodCollision := CollisionShape3D.new()
	nodCollision.shape = resShape
	nodBody.add_child(nodCollision)
	if intSteps == 0:
		var resMesh := BoxMesh.new()
		resMesh.size = resShape.size
		resMesh.material = resMaterial
		var nodMesh := MeshInstance3D.new()
		nodMesh.mesh = resMesh
		nodBody.add_child(nodMesh)
	add_child(nodBody)
	if intSteps > 0:
		var vc3Flat := Vector3(vc3Run.x, 0, vc3Run.z)
		var vc3Dir := vc3Flat.normalized()
		var fltDepth := vc3Flat.length() / intSteps
		var vc3Side := Vector3.UP.cross(vc3Dir).normalized()
		for intStep in intSteps:
			var fltStepTop := vc3High.y * float(intStep + 1) / intSteps
			var vc3Mid := vc3Low + vc3Dir * fltDepth * (intStep + 0.5)
			var vc3Size := Vector3(fltWidth, fltStepTop, fltDepth)
			var resMesh := BoxMesh.new()
			resMesh.size = vc3Size
			resMesh.material = resMaterial
			var nodMesh := MeshInstance3D.new()
			nodMesh.mesh = resMesh
			nodMesh.transform = Transform3D(Basis(vc3Side, Vector3.UP, vc3Dir), Vector3(vc3Mid.x, fltStepTop * 0.5, vc3Mid.z))
			add_child(nodMesh)


## Ground, scattered boxes for the horde to flow around, and the objective
## beacon. Returns the boxes' XZ footprints for the flow field.
func _build_level() -> Array[Rect2]:
	var nodGround := StaticBody3D.new()
	var resPlane := PlaneMesh.new()
	resPlane.size = Vector2(800, 800)
	var objNoise := FastNoiseLite.new()
	objNoise.frequency = 0.03
	var resNoiseTexture := NoiseTexture2D.new()
	resNoiseTexture.noise = objNoise
	resNoiseTexture.seamless = true
	resNoiseTexture.width = 256
	resNoiseTexture.height = 256
	var resGroundMaterial := StandardMaterial3D.new()
	resGroundMaterial.albedo_texture = resNoiseTexture
	resGroundMaterial.albedo_color = Color(0.34, 0.3, 0.25)
	resGroundMaterial.uv1_scale = Vector3(80, 80, 1)
	resGroundMaterial.roughness = 1.0
	resPlane.material = resGroundMaterial
	var nodGroundMesh := MeshInstance3D.new()
	nodGroundMesh.mesh = resPlane
	nodGround.add_child(nodGroundMesh)
	var nodGroundCollision := CollisionShape3D.new()
	nodGroundCollision.shape = WorldBoundaryShape3D.new()
	nodGround.add_child(nodGroundCollision)
	add_child(nodGround)

	var objReservedArray := _build_terrace()
	var objRectArray: Array[Rect2] = []
	var objRng := RandomNumberGenerator.new()
	objRng.seed = 1337
	var resBoxMaterial := StandardMaterial3D.new()
	resBoxMaterial.albedo_color = Color(0.24, 0.23, 0.25)
	resBoxMaterial.roughness = 0.85
	var vc2Start := Vector2(PLAYER_START.x, PLAYER_START.z)
	var vc2Goal := Vector2(OBJECTIVE.x, OBJECTIVE.z)
	var intTries := 0
	while objRectArray.size() < 40 and intTries < 2000:
		intTries += 1
		var vc3Size := Vector3(objRng.randf_range(2.0, 9.0), objRng.randf_range(1.2, 4.0), objRng.randf_range(2.0, 9.0))
		var vc2Centre := Vector2(objRng.randf_range(-ARENA_HALF + 6.0, ARENA_HALF - 6.0), objRng.randf_range(-ARENA_HALF + 6.0, ARENA_HALF - 6.0))
		var objRect := Rect2(vc2Centre - Vector2(vc3Size.x, vc3Size.z) * 0.5, Vector2(vc3Size.x, vc3Size.z))
		if objRect.grow(6.0).has_point(vc2Start) or objRect.grow(6.0).has_point(vc2Goal):
			continue
		var bolClear := true
		for objOther in objReservedArray:
			if objOther.grow(3.0).intersects(objRect):
				bolClear = false
		for objOther in objRectArray:
			if objOther.grow(3.0).intersects(objRect):
				bolClear = false
				break
		if not bolClear:
			continue
		objRectArray.append(objRect)
		var nodBody := StaticBody3D.new()
		nodBody.position = Vector3(vc2Centre.x, vc3Size.y * 0.5, vc2Centre.y)
		var resMesh := BoxMesh.new()
		resMesh.size = vc3Size
		resMesh.material = resBoxMaterial
		var nodMesh := MeshInstance3D.new()
		nodMesh.mesh = resMesh
		nodBody.add_child(nodMesh)
		var resShape := BoxShape3D.new()
		resShape.size = vc3Size
		var nodCollision := CollisionShape3D.new()
		nodCollision.shape = resShape
		nodBody.add_child(nodCollision)
		add_child(nodBody)

	var resBeaconMaterial := StandardMaterial3D.new()
	resBeaconMaterial.albedo_color = Color(1.0, 0.5, 0.15)
	resBeaconMaterial.emission_enabled = true
	resBeaconMaterial.emission = Color(1.0, 0.45, 0.1)
	resBeaconMaterial.emission_energy_multiplier = 4.0
	var resCylinder := CylinderMesh.new()
	resCylinder.top_radius = 0.4
	resCylinder.bottom_radius = 0.8
	resCylinder.height = 24.0
	resCylinder.material = resBeaconMaterial
	var nodBeacon := MeshInstance3D.new()
	nodBeacon.mesh = resCylinder
	nodBeacon.position = OBJECTIVE + Vector3(0, 12, 0)
	add_child(nodBeacon)
	var nodGlow := OmniLight3D.new()
	nodGlow.position = OBJECTIVE + Vector3(0, 3, 0)
	nodGlow.light_color = Color(1.0, 0.5, 0.2)
	nodGlow.light_energy = 3.0
	nodGlow.omni_range = 18.0
	add_child(nodGlow)
	return objRectArray


func _build_hud() -> void:
	var nodLayer := CanvasLayer.new()
	add_child(nodLayer)
	nodHud = Label.new()
	nodHud.position = Vector2(16, 12)
	nodHud.add_theme_font_size_override("font_size", 15)
	nodHud.add_theme_color_override("font_outline_color", Color.BLACK)
	nodHud.add_theme_constant_override("outline_size", 5)
	nodLayer.add_child(nodHud)
