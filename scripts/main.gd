extends Node3D
## The playable level: fight from the start to the objective beacon.
##
## Everything to tweak lives in main.tscn so it can be edited in the editor:
## the WorldEnvironment, the sun, the Level (ground, terrace, obstacle boxes,
## objective, health pickups), the Player (player/player.tscn), the Horde
## (crowd size, LOD distances and fades, behaviour, all in the Inspector) and
## the GameHud (ui/game_hud.tscn: health bar, win and death screens, the
## level's rules). This script only
## links them up, and adds a default for any that is missing. The stats HUD
## (F3) and the input map are made here.

const PLAYER_SCENE := preload("res://player/player.tscn")
const GAME_HUD_SCENE := preload("res://ui/game_hud.tscn")

var nodPlayer: Player
var nodHorde: Horde
## Health bar, objective and the win/death screens (ui/game_hud.tscn).
var nodGameHud: GameHud
var nodHud: Label
var _fltFpsSmooth := 60.0


func _ready() -> void:
	_setup_input()
	_ensure_environment()
	_ensure_level()

	nodPlayer = get_node_or_null("Player") as Player
	if nodPlayer == null:
		push_warning("main.tscn has no Player; adding player/player.tscn at the start.")
		nodPlayer = PLAYER_SCENE.instantiate() as Player
		nodPlayer.name = "Player"
		add_child(nodPlayer)
		nodPlayer.global_position = TestLevel.PLAYER_START
		nodPlayer.reset_physics_interpolation()  # a teleport, not movement to smooth

	nodHorde = get_node_or_null("Horde") as Horde
	if nodHorde == null:
		push_warning("main.tscn has no Horde; adding one with default settings.")
		nodHorde = Horde.new()
		nodHorde.name = "Horde"
		nodHorde.fltArenaHalf = TestLevel.ARENA_HALF
		nodHorde.nodObstacles = get_node_or_null("Level/Obstacles") as Node3D
		nodHorde.nodPlayer = nodPlayer
		add_child(nodHorde)
	if nodHorde.nodPlayer == null:
		nodHorde.nodPlayer = nodPlayer
	if nodHorde.nodCamera == null:
		nodHorde.nodCamera = nodPlayer.nodCamera
	nodPlayer.nodHorde = nodHorde

	nodGameHud = get_node_or_null("GameHud") as GameHud
	if nodGameHud == null:
		push_warning("main.tscn has no GameHud; adding ui/game_hud.tscn.")
		nodGameHud = GAME_HUD_SCENE.instantiate() as GameHud
		nodGameHud.name = "GameHud"
		add_child(nodGameHud)
	if nodGameHud.nodPlayer == null:
		nodGameHud.nodPlayer = nodPlayer
	if nodGameHud.nodHorde == null:
		nodGameHud.nodHorde = nodHorde
	if nodGameHud.nodObjective == null:
		nodGameHud.nodObjective = get_node_or_null("Level/Objective") as Objective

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
		"Zombies: %d   (%d chasing you)" % [nodHorde.intCount, dicStats.chasing],
		"  3D near: %d / cap %d    flipbook mid: %d    posed triangles far: %d" % [dicStats.near, nodHorde.intNearCap, dicStats.mid, dicStats.far],
		"Fight: %d swings, %d hits, %d kills   knocked/down now: %d   grabbing you: %d%s" % [
			nodPlayer.intSwings, nodPlayer.intHitsLanded, dicStats.kills, dicStats.knocked, dicStats.grabbing,
			"   CHARGE %d%%" % roundi(nodPlayer.charge_shown() * 100.0) if nodPlayer.charge_shown() >= 0.0 else ""],
		"Horde CPU: sim %.2f ms, tiers %.2f ms   flow field rebuild %.0f ms (background thread)" % [dicStats.sim_ms, dicStats.tier_ms, dicStats.flow_ms],
		"Draw calls: %d   sprite atlas: %s" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), dicStats.atlas],
		"Bosses: %d   (%d killed)   boss sprites: %s" % [dicStats.bosses, dicStats.boss_kills, dicStats.boss_atlas],
		"",
		"Reach the beacon. Zombies that grab you hurt you; green crosses heal, and health slowly regrows out of a fight.",
		"WASD move   Shift sprint   Mouse look   Esc free mouse   R restart (after winning or dying)",
		"Left mouse: tap to swing (keep tapping for back-and-forth), hold to charge a heavy swing,",
		"   tap again just after a strong charged swing to shoulder barge",
		"= / -  add or remove 100 zombies    [ / ]  3D cap -/+ 8",
		"F2 tier colours (red 3D, yellow sprites, blue far)   V vsync   F3 hide this",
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


## Use the Level authored in main.tscn; build the default one if it's missing.
func _ensure_level() -> void:
	if get_node_or_null("Level") != null:
		return
	push_warning("main.tscn has no Level; building the default test arena.")
	var nodLevel := TestLevel.build()
	add_child(nodLevel)
	move_child(nodLevel, 0)


func _build_hud() -> void:
	var nodLayer := CanvasLayer.new()
	add_child(nodLayer)
	nodHud = Label.new()
	nodHud.position = Vector2(16, 12)
	nodHud.add_theme_font_size_override("font_size", 15)
	nodHud.add_theme_color_override("font_outline_color", Color.BLACK)
	nodHud.add_theme_constant_override("outline_size", 5)
	nodLayer.add_child(nodHud)
