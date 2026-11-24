class_name Objective
extends Node3D
## The level's goal (main.tscn: Level/Objective). Reach it to win: when the
## player comes within fltReachRadius (flat distance) it emits `reached`
## once, and the GameHud shows the win screen. Move the node to move the
## goal; the Beacon and Glow children are only its look. The Zone child
## (a flat ring) shows the reach radius on the ground and is resized to it.

signal reached

## How close the player has to get, in metres.
@export_range(0.5, 20.0, 0.1) var fltReachRadius := 4.0

var bolReached := false
var _nodPlayer: Player

@onready var nodZone: MeshInstance3D = get_node_or_null("Zone") as MeshInstance3D


func _ready() -> void:
	add_to_group("objective")
	_fit_zone()


func _physics_process(_fltDelta: float) -> void:
	if bolReached:
		return
	if _nodPlayer == null or not is_instance_valid(_nodPlayer):
		_nodPlayer = get_tree().get_first_node_in_group("player") as Player
		if _nodPlayer == null:
			return
	if _nodPlayer.bolDead:
		return
	if flat_distance_to(_nodPlayer.global_position) <= fltReachRadius:
		bolReached = true
		reached.emit()


## Flat (XZ) distance from vc3Point to the goal.
func flat_distance_to(vc3Point: Vector3) -> float:
	var vc3Offset := vc3Point - global_position
	return Vector2(vc3Offset.x, vc3Offset.z).length()


func _fit_zone() -> void:
	if nodZone == null:
		return
	var resTorus := nodZone.mesh as TorusMesh
	if resTorus:
		resTorus.outer_radius = fltReachRadius
		resTorus.inner_radius = maxf(fltReachRadius - 0.25, 0.05)
