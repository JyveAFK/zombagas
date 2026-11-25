class_name GameHud
extends CanvasLayer
## The game's HUD and the rules of the level (scene: ui/game_hud.tscn,
## instanced in main.tscn as GameHud). Lay it out and restyle it in the
## editor; this script only fills it in:
##
##   HealthBar / HealthText   the player's health, bottom left
##   ObjectiveText            what to do, how far the goal is and the time, top right
##   Toast                    short notes ("+35 health"), fades out
##   HurtFlash                red screen edges when hurt (shaders/hurt_vignette)
##   Message / Box / Title, Body   the win and death screens
##
## Win: the player reaches the Objective. Lose: the player's health hits 0.
## Either way the controls stop, the screen shows the time and kills, and
## the restart key (R), or a click once fltRestartDelay has passed, reloads
## the level.

@export_group("Links")
## Empty = the first node in group "player" / "objective"; main.gd also
## sets these.
@export var nodPlayer: Player
@export var nodObjective: Objective
## For the kill count (optional).
@export var nodHorde: Horde
@export_group("Rules")
## Seconds after winning or dying before a click restarts (R works at once).
@export_range(0.0, 10.0, 0.1) var fltRestartDelay := 1.5
## Below this share of max health the bar turns red and the edges pulse.
@export_range(0.0, 1.0, 0.05) var fltLowHealth := 0.3
@export_group("Text")
@export var strObjectiveText := "Reach the beacon"
@export var strWinTitle := "You made it!"
@export var strDeathTitle := "You were overrun"
@export_group("Colours")
@export var colHealthy := Color(0.35, 0.85, 0.35)
@export var colLow := Color(0.9, 0.2, 0.15)
@export_group("")

signal level_won
signal level_lost

const STATE_PLAYING := 0
const STATE_WON := 1
const STATE_DEAD := 2

var intState := STATE_PLAYING
var fltElapsed := 0.0
var _fltEndedFor := 0.0
var _fltHurtFlash := 0.0
var _fltToastLeft := 0.0
var _resBarFill: StyleBoxFlat

@onready var nodHealthBar: ProgressBar = $HealthBar
@onready var nodHealthText: Label = $HealthBar/HealthText
@onready var nodObjectiveText: Label = $ObjectiveText
@onready var nodToast: Label = $Toast
@onready var nodHurtFlash: ColorRect = $HurtFlash
@onready var nodMessage: Control = $Message
@onready var nodTitle: Label = $Message/Box/Margin/Lines/Title
@onready var nodBody: Label = $Message/Box/Margin/Lines/Body


func _ready() -> void:
	if not InputMap.has_action("restart"):
		InputMap.add_action("restart")
		var objKey := InputEventKey.new()
		objKey.physical_keycode = KEY_R
		InputMap.action_add_event("restart", objKey)
	nodMessage.visible = false
	nodToast.modulate.a = 0.0
	# own copy of the fill style so its colour can change
	var resFill := nodHealthBar.get_theme_stylebox("fill")
	if resFill is StyleBoxFlat:
		_resBarFill = resFill.duplicate() as StyleBoxFlat
		nodHealthBar.add_theme_stylebox_override("fill", _resBarFill)
	# the links may be set by main.gd after this; connect on the first frame
	_link.call_deferred()


func _link() -> void:
	if nodPlayer == null:
		nodPlayer = get_tree().get_first_node_in_group("player") as Player
	if nodObjective == null:
		nodObjective = get_tree().get_first_node_in_group("objective") as Objective
	if nodPlayer:
		nodPlayer.health_changed.connect(_on_health_changed)
		nodPlayer.hurt.connect(_on_hurt)
		nodPlayer.healed.connect(_on_healed)
		nodPlayer.died.connect(_on_died)
		_on_health_changed(nodPlayer.fltHealth, nodPlayer.fltMaxHealth)
	if nodObjective:
		nodObjective.reached.connect(_on_reached)
	else:
		push_warning("GameHud: no Objective in the level, so the level can't be won.")


func _process(fltDelta: float) -> void:
	if intState == STATE_PLAYING:
		fltElapsed += fltDelta
	else:
		_fltEndedFor += fltDelta

	_fltHurtFlash = maxf(_fltHurtFlash - fltDelta * 1.6, 0.0)
	var resFlash := nodHurtFlash.material as ShaderMaterial
	if resFlash:
		var fltLowAmount := 0.0
		if nodPlayer and intState == STATE_PLAYING and nodPlayer.fltMaxHealth > 0.0:
			var fltShare := nodPlayer.fltHealth / nodPlayer.fltMaxHealth
			if fltShare < fltLowHealth:
				fltLowAmount = 0.4 + 0.6 * (1.0 - fltShare / maxf(fltLowHealth, 0.01))
		resFlash.set_shader_parameter("intensity", minf(_fltHurtFlash, 0.8))
		resFlash.set_shader_parameter("low_health", fltLowAmount)

	if _fltToastLeft > 0.0:
		_fltToastLeft -= fltDelta
		nodToast.modulate.a = clampf(_fltToastLeft / 0.5, 0.0, 1.0)

	if nodObjective and nodPlayer and intState == STATE_PLAYING:
		nodObjectiveText.text = "%s   %d m   %s" % [strObjectiveText,
				roundi(nodObjective.flat_distance_to(nodPlayer.global_position)), _time_text(fltElapsed)]


func _unhandled_input(objEvent: InputEvent) -> void:
	if intState == STATE_PLAYING:
		return
	var bolClick := objEvent is InputEventMouseButton and objEvent.is_pressed() and _fltEndedFor >= fltRestartDelay
	if objEvent.is_action_pressed("restart") or bolClick:
		get_viewport().set_input_as_handled()
		restart()


func restart() -> void:
	get_tree().reload_current_scene()


func toast(strText: String, fltSeconds := 1.6) -> void:
	nodToast.text = strText
	_fltToastLeft = fltSeconds
	nodToast.modulate.a = 1.0


func _on_health_changed(fltHealth: float, fltMax: float) -> void:
	nodHealthBar.max_value = fltMax
	nodHealthBar.value = fltHealth
	nodHealthText.text = "%d / %d" % [ceili(fltHealth), roundi(fltMax)]
	if _resBarFill:
		var fltShare := fltHealth / maxf(fltMax, 0.01)
		_resBarFill.bg_color = colLow if fltShare <= fltLowHealth else colHealthy


func _on_hurt(fltAmount: float) -> void:
	# a steady drip of grab damage keeps the edges red; big hits flash more
	_fltHurtFlash = minf(maxf(_fltHurtFlash, 0.35) + fltAmount * 0.05, 0.8)


func _on_healed(fltAmount: float) -> void:
	if fltAmount >= 1.0:
		toast("+%d health" % roundi(fltAmount))


func _on_reached() -> void:
	if intState != STATE_PLAYING:
		return
	intState = STATE_WON
	if nodPlayer:
		nodPlayer.bolControlsLocked = true
		nodPlayer.bolInvulnerable = true
	_show_message(strWinTitle)
	level_won.emit()


func _on_died() -> void:
	if intState != STATE_PLAYING:
		return
	intState = STATE_DEAD
	_fltHurtFlash = 0.8
	_show_message(strDeathTitle)
	level_lost.emit()


func _show_message(strTitle: String) -> void:
	_fltEndedFor = 0.0
	nodTitle.text = strTitle
	var strLineArray := PackedStringArray(["Time  %s" % _time_text(fltElapsed)])
	if nodHorde:
		strLineArray.append("Zombies put down  %d" % int(nodHorde.dicStats.kills))
	if intState == STATE_DEAD and nodObjective and nodPlayer:
		strLineArray.append("%d m short of the beacon" % roundi(nodObjective.flat_distance_to(nodPlayer.global_position)))
	strLineArray.append("")
	strLineArray.append("Press R or click to play again")
	nodBody.text = "\n".join(strLineArray)
	nodMessage.visible = true
	nodObjectiveText.text = ""


static func _time_text(fltSeconds: float) -> String:
	var intWhole := int(fltSeconds)
	return "%d:%02d" % [int(intWhole / 60.0), intWhole % 60]
