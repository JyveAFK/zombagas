class_name Player
extends CharacterBody3D
## Stand-in player: a capsule with a placeholder bat, an over-the-shoulder
## camera, and WASD movement that slows down when the crowd hems you in.
## Melee combat arrives in step 2.

const WALK_SPEED := 5.0
const SPRINT_SPEED := 8.0
const ACCEL := 25.0
const GRAVITY := 20.0
const MOUSE_SENSITIVITY := 0.0025
## Camera pivots at head height, sits off the right shoulder, and stays close.
const PIVOT_HEIGHT := 1.6
const SHOULDER_OFFSET := Vector3(0.55, 0.1, 0.0)
const CAMERA_DISTANCE := 2.3

## 0 = free, 1 = fully hemmed in. Written every frame by the horde.
var crowd_drag := 0.0

var camera: Camera3D
var _yaw: Node3D
var _pitch: Node3D
var _visual: Node3D


func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	_visual = _build_visual()
	add_child(_visual)

	_yaw = Node3D.new()
	_yaw.position.y = PIVOT_HEIGHT
	add_child(_yaw)
	_pitch = Node3D.new()
	_pitch.rotation.x = -0.2
	_yaw.add_child(_pitch)
	var arm := SpringArm3D.new()
	arm.position = SHOULDER_OFFSET
	arm.spring_length = CAMERA_DISTANCE
	arm.margin = 0.2
	var probe := SphereShape3D.new()
	probe.radius = 0.2
	arm.shape = probe
	arm.add_excluded_object(get_rid())
	_pitch.add_child(arm)

	camera = Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.05
	camera.far = 600.0
	arm.add_child(camera)
	camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_yaw.rotate_y(-motion.relative.x * MOUSE_SENSITIVITY)
		_pitch.rotation.x = clampf(_pitch.rotation.x - motion.relative.y * MOUSE_SENSITIVITY, -1.2, 0.7)
	elif event is InputEventMouseButton and event.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := _yaw.global_basis * Vector3(input.x, 0.0, input.y)
	dir.y = 0.0
	dir = dir.normalized() * minf(input.length(), 1.0)
	var top := SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED
	top *= 1.0 - 0.75 * crowd_drag
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(dir * top, ACCEL * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	if hv.length_squared() > 0.2:
		_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-hv.x, -hv.z), minf(1.0, delta * 12.0))


func _build_visual() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.33
	cap.height = 1.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.36, 0.62)
	cap.material = mat
	body.mesh = cap
	body.position.y = 0.9
	root.add_child(body)

	var bat := MeshInstance3D.new()
	var bat_mesh := BoxMesh.new()
	bat_mesh.size = Vector3(0.07, 0.07, 0.9)
	var bat_mat := StandardMaterial3D.new()
	bat_mat.albedo_color = Color(0.45, 0.3, 0.18)
	bat_mesh.material = bat_mat
	bat.mesh = bat_mesh
	bat.position = Vector3(0.4, 1.05, -0.2)
	bat.rotation.x = 0.5
	root.add_child(bat)
	return root
