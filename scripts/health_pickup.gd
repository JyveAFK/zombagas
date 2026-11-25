class_name HealthPickup
extends Node3D
## A health pickup (scene: pickups/health_pickup.tscn). Drop instances of it
## anywhere in the level (main.tscn keeps them under Level/Pickups) and move
## them in the editor. Walking within fltPickupRadius heals the player by
## fltHealAmount. It only checks distance, so it needs no physics setup.
##
## The look is the Visual child: swap or restyle it freely. It spins and
## bobs, and hides while the pickup is used up.

signal picked_up(fltHealed: float)

## Health given.
@export_range(1.0, 200.0, 1.0) var fltHealAmount := 35.0
## How close (metres, flat distance) the player has to come.
@export_range(0.3, 5.0, 0.05) var fltPickupRadius := 1.2
## True leaves it alone while the player is at full health, so it isn't
## wasted.
@export var bolOnlyWhenHurt := true
## Seconds until it comes back after being taken; 0 = only once.
@export_range(0.0, 300.0, 1.0) var fltRespawnTime := 0.0
## Spin (radians a second) and bob (metres) of the Visual.
@export var fltSpinSpeed := 1.5
@export var fltBobHeight := 0.15

var bolAvailable := true
var _fltRespawnLeft := 0.0
var _fltTime := 0.0
var _nodPlayer: Player
var _vc3VisualRest := Vector3.ZERO

@onready var nodVisual: Node3D = get_node_or_null("Visual") as Node3D


func _ready() -> void:
	add_to_group("health_pickups")
	_fltTime = randf() * TAU  # so a row of them doesn't bob in step
	if nodVisual:
		_vc3VisualRest = nodVisual.position


func _physics_process(fltDelta: float) -> void:
	if not bolAvailable:
		if fltRespawnTime <= 0.0:
			return
		_fltRespawnLeft -= fltDelta
		if _fltRespawnLeft <= 0.0:
			_set_available(true)
		return
	if _nodPlayer == null or not is_instance_valid(_nodPlayer):
		_nodPlayer = get_tree().get_first_node_in_group("player") as Player
		if _nodPlayer == null:
			return
	if _nodPlayer.bolDead or (bolOnlyWhenHurt and not _nodPlayer.is_hurt()):
		return
	var vc3Offset := _nodPlayer.global_position - global_position
	if absf(vc3Offset.y) > 2.5:
		return
	if Vector2(vc3Offset.x, vc3Offset.z).length_squared() > fltPickupRadius * fltPickupRadius:
		return
	var fltHealed := _nodPlayer.heal(fltHealAmount)
	picked_up.emit(fltHealed)
	_set_available(false)
	_fltRespawnLeft = fltRespawnTime


func _process(fltDelta: float) -> void:
	if nodVisual == null or not bolAvailable:
		return
	_fltTime += fltDelta
	nodVisual.rotation.y = _fltTime * fltSpinSpeed
	nodVisual.position = _vc3VisualRest + Vector3(0.0, sin(_fltTime * 2.2) * fltBobHeight, 0.0)


func _set_available(bolOn: bool) -> void:
	bolAvailable = bolOn
	visible = bolOn
