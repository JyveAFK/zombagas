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
var fltCrowdDrag := 0.0

var nodCamera: Camera3D
var _nodYaw: Node3D
var _nodPitch: Node3D
var _nodVisual: Node3D


func _ready() -> void:
	var resShape := CapsuleShape3D.new()
	resShape.radius = 0.35
	resShape.height = 1.8
	var nodCollision := CollisionShape3D.new()
	nodCollision.shape = resShape
	nodCollision.position.y = 0.9
	add_child(nodCollision)

	_nodVisual = _build_visual()
	add_child(_nodVisual)

	_nodYaw = Node3D.new()
	_nodYaw.position.y = PIVOT_HEIGHT
	add_child(_nodYaw)
	_nodPitch = Node3D.new()
	_nodPitch.rotation.x = -0.2
	_nodYaw.add_child(_nodPitch)
	var nodArm := SpringArm3D.new()
	nodArm.position = SHOULDER_OFFSET
	nodArm.spring_length = CAMERA_DISTANCE
	nodArm.margin = 0.2
	var resProbe := SphereShape3D.new()
	resProbe.radius = 0.2
	nodArm.shape = resProbe
	nodArm.add_excluded_object(get_rid())
	_nodPitch.add_child(nodArm)

	nodCamera = Camera3D.new()
	nodCamera.fov = 70.0
	nodCamera.near = 0.05
	nodCamera.far = 600.0
	nodArm.add_child(nodCamera)
	nodCamera.make_current()


func _unhandled_input(objEvent: InputEvent) -> void:
	if objEvent is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var objMotion := objEvent as InputEventMouseMotion
		_nodYaw.rotate_y(-objMotion.relative.x * MOUSE_SENSITIVITY)
		_nodPitch.rotation.x = clampf(_nodPitch.rotation.x - objMotion.relative.y * MOUSE_SENSITIVITY, -1.2, 0.7)
	elif objEvent is InputEventMouseButton and objEvent.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif objEvent.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(fltDelta: float) -> void:
	var vc2Input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var vc3Dir := _nodYaw.global_basis * Vector3(vc2Input.x, 0.0, vc2Input.y)
	vc3Dir.y = 0.0
	vc3Dir = vc3Dir.normalized() * minf(vc2Input.length(), 1.0)
	var fltTopSpeed := SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED
	fltTopSpeed *= 1.0 - 0.75 * fltCrowdDrag
	var vc3Horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(vc3Dir * fltTopSpeed, ACCEL * fltDelta)
	velocity.x = vc3Horizontal.x
	velocity.z = vc3Horizontal.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * fltDelta
	move_and_slide()
	if vc3Horizontal.length_squared() > 0.2:
		_nodVisual.rotation.y = lerp_angle(_nodVisual.rotation.y, atan2(-vc3Horizontal.x, -vc3Horizontal.z), minf(1.0, fltDelta * 12.0))


func _build_visual() -> Node3D:
	var nodRoot := Node3D.new()
	var nodBody := MeshInstance3D.new()
	var resCapsule := CapsuleMesh.new()
	resCapsule.radius = 0.33
	resCapsule.height = 1.8
	var resMaterial := StandardMaterial3D.new()
	resMaterial.albedo_color = Color(0.22, 0.36, 0.62)
	resCapsule.material = resMaterial
	nodBody.mesh = resCapsule
	nodBody.position.y = 0.9
	nodRoot.add_child(nodBody)

	var nodBat := MeshInstance3D.new()
	var resBatMesh := BoxMesh.new()
	resBatMesh.size = Vector3(0.07, 0.07, 0.9)
	var resBatMaterial := StandardMaterial3D.new()
	resBatMaterial.albedo_color = Color(0.45, 0.3, 0.18)
	resBatMesh.material = resBatMaterial
	nodBat.mesh = resBatMesh
	nodBat.position = Vector3(0.4, 1.05, -0.2)
	nodBat.rotation.x = 0.5
	nodRoot.add_child(nodBat)
	return nodRoot
