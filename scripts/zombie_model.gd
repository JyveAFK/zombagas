class_name ZombieModel
extends Node3D
## Stand-in zombie built from boxes, with a shamble driven from code.
##
## Used two ways: as the full 3D near tier, and as the model the impostor
## baker photographs to make the flipbook sprites. Both read the same walk
## phase (0..1), so a zombie keeps its stride when it changes tier.
## Faces -Z, like every Godot node.

const HIP_HEIGHT := 0.92

static var _boxes := {}
static var _materials := {}

var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _parts: Array[MeshInstance3D] = []


func _init() -> void:
	var skin := _material("skin", Color(0.42, 0.52, 0.36))
	var shirt := _material("shirt", Color(0.40, 0.31, 0.26))
	var pants := _material("pants", Color(0.20, 0.22, 0.30))

	_hips = _pivot(self, Vector3(0, HIP_HEIGHT, 0))
	_part(_hips, Vector3(0.38, 0.18, 0.22), Vector3(0, 0.02, 0), pants)
	_leg_l = _pivot(_hips, Vector3(-0.11, 0, 0))
	_part(_leg_l, Vector3(0.15, 0.92, 0.17), Vector3(0, -0.46, 0), pants)
	_leg_r = _pivot(_hips, Vector3(0.11, 0, 0))
	_part(_leg_r, Vector3(0.15, 0.92, 0.17), Vector3(0, -0.46, 0), pants)

	_torso = _pivot(_hips, Vector3(0, 0.1, 0))
	_part(_torso, Vector3(0.42, 0.55, 0.24), Vector3(0, 0.28, 0), shirt)
	_head = _pivot(_torso, Vector3(0, 0.6, 0))
	_part(_head, Vector3(0.22, 0.26, 0.24), Vector3(0, 0.13, -0.02), skin)
	_arm_l = _pivot(_torso, Vector3(-0.27, 0.5, 0))
	_part(_arm_l, Vector3(0.11, 0.62, 0.11), Vector3(0, -0.31, 0), skin)
	_arm_r = _pivot(_torso, Vector3(0.27, 0.5, 0))
	_part(_arm_r, Vector3(0.11, 0.62, 0.11), Vector3(0, -0.31, 0), skin)
	set_pose(0.0)


## Pose the walk cycle. phase is 0..1 over one full stride.
func set_pose(phase: float) -> void:
	var s := sin(phase * TAU)
	var c := cos(phase * TAU)
	_leg_l.rotation.x = s * 0.5
	_leg_r.rotation.x = -s * 0.5
	_hips.position.y = HIP_HEIGHT + absf(c) * 0.03
	_hips.rotation.y = s * 0.12
	_torso.rotation = Vector3(-0.3, 0.0, s * 0.06)
	# arms reach forward (+X rotation swings a hanging arm toward -Z)
	_arm_l.rotation = Vector3(1.3 + s * 0.15, 0.0, -0.08)
	_arm_r.rotation = Vector3(1.4 - s * 0.15, 0.0, 0.08)
	_head.rotation = Vector3(0.15, 0.0, 0.28 + c * 0.05)


## Static "far" stance for the distant crowd: arms raised and reaching,
## legs mid-stride. variant 0..3 changes the arm height and stride a little.
func set_far_pose(variant: int) -> void:
	var v := float(variant)
	set_pose(0.2 + v * 0.18)
	_torso.rotation = Vector3(-0.35, 0.0, (v - 1.5) * 0.05)
	# both arms stretched out in front, slightly raised, hands close together
	_arm_l.rotation = Vector3(1.55 + v * 0.05, 0.0, 0.12)
	_arm_r.rotation = Vector3(1.65 - v * 0.04, 0.0, -0.12)
	_head.rotation = Vector3(0.1, 0.0, 0.25 - v * 0.15)


## Draw a colour over the whole body (tier debug view). null clears it.
func set_debug_overlay(mat: Material) -> void:
	for p in _parts:
		p.material_overlay = mat


func _pivot(parent: Node3D, at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at
	parent.add_child(n)
	return n


func _part(parent: Node3D, size: Vector3, offset: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _box(size)
	mi.material_override = mat
	mi.position = offset
	parent.add_child(mi)
	_parts.append(mi)


static func _material(key: String, color: Color) -> StandardMaterial3D:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		_materials[key] = m
	return _materials[key]


static func _box(size: Vector3) -> BoxMesh:
	var key := str(size)
	if not _boxes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_boxes[key] = b
	return _boxes[key]
