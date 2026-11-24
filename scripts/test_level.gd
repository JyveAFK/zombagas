class_name TestLevel
extends RefCounted
## Builds the default test arena as a "Level" node: ground, a raised terrace
## with a staircase and a ramp, scattered boxes for the horde to flow around,
## and the objective beacon.
##
## main.tscn already holds this level, so edit it there in the editor. This is
## only used by tests/make_main_scene.gd to regenerate the scene, or by
## main.gd as a fallback if the Level node is missing.
##
## Level layout (the names main.gd and the Horde node look for):
##   Level/Ground      walkable
##   Level/Terrace     walkable: block, stairs and ramp (heights come from
##                     raycasting the collision, so any walkable shape works)
##   Level/Obstacles   every box collision shape in here blocks the horde's
##                     flow field (its footprint seen from above)
##   Level/Objective   the beacon to reach (scripts/objective.gd)
##   Level/Pickups     health pickups (pickups/health_pickup.tscn)

const ARENA_HALF := 80.0
const PLAYER_START := Vector3(0.0, 0.2, ARENA_HALF - 8.0)
const OBJECTIVE := Vector3(0.0, 0.0, -ARENA_HALF + 8.0)
const BOX_COUNT := 40
## Where the default level puts its health pickups, along the route.
const PICKUP_SPOTS := [
	Vector3(6, 0, 52), Vector3(-14, 0, 36), Vector3(14, 0, 16), Vector3(-8, 0, 2),
	Vector3(0, 3, -28), Vector3(24, 3, -30), Vector3(-10, 0, -52),
]


## The whole level as one node tree. Set the owner of every node to the scene
## root yourself if it's going to be saved.
static func build() -> Node3D:
	var nodLevel := Node3D.new()
	nodLevel.name = "Level"
	nodLevel.add_child(_build_ground())
	var nodTerrace := Node3D.new()
	nodTerrace.name = "Terrace"
	nodLevel.add_child(nodTerrace)
	var objReservedArray := _build_terrace(nodTerrace)
	var nodObstacles := Node3D.new()
	nodObstacles.name = "Obstacles"
	nodLevel.add_child(nodObstacles)
	_build_boxes(nodObstacles, objReservedArray)
	nodLevel.add_child(_build_objective())
	nodLevel.add_child(build_pickups())
	return nodLevel


## A Pickups node with a health pickup at each of PICKUP_SPOTS.
static func build_pickups() -> Node3D:
	var nodPickups := Node3D.new()
	nodPickups.name = "Pickups"
	var resPickup := load("res://pickups/health_pickup.tscn") as PackedScene
	for intSpot in PICKUP_SPOTS.size():
		var nodPickup := resPickup.instantiate() as Node3D
		nodPickup.name = "HealthPickup%d" % (intSpot + 1)
		nodPickup.position = PICKUP_SPOTS[intSpot]
		nodPickups.add_child(nodPickup)
	return nodPickups


## Give every node under nodNode (but not nodNode's own owner) the owner
## nodOwner, so it is saved with the scene.
static func set_owner_recursive(nodNode: Node, nodOwner: Node) -> void:
	for nodChild in nodNode.get_children():
		nodChild.owner = nodOwner
		set_owner_recursive(nodChild, nodOwner)


static func _build_ground() -> StaticBody3D:
	var nodGround := StaticBody3D.new()
	nodGround.name = "Ground"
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
	nodGroundMesh.name = "Mesh"
	nodGroundMesh.mesh = resPlane
	nodGround.add_child(nodGroundMesh)
	var nodGroundCollision := CollisionShape3D.new()
	nodGroundCollision.name = "Collision"
	nodGroundCollision.shape = WorldBoundaryShape3D.new()
	nodGround.add_child(nodGroundCollision)
	return nodGround


## A raised terrace across the route to the objective, with a staircase on
## its front and a ramp on its east end, to test the horde on uneven ground.
## Returns the footprint to keep the random boxes clear of.
static func _build_terrace(nodParent: Node3D) -> Array[Rect2]:
	var resMaterial := StandardMaterial3D.new()
	resMaterial.albedo_color = Color(0.42, 0.4, 0.37)
	resMaterial.roughness = 0.9
	var fltTop := 3.0
	# terrace block: x -35..35, z -37..-19
	nodParent.add_child(_make_box("Block", Vector3(0, fltTop * 0.5, -28), Vector3(70, fltTop, 18), resMaterial))
	# staircase down the front, centred, 10 m wide, 9 m run
	nodParent.add_child(_make_slope("Stairs", Vector3(0, 0, -10), Vector3(0, fltTop, -19), 10.0, resMaterial, 10))
	# ramp off the east end, 8 m wide, 15 m run
	nodParent.add_child(_make_slope("Ramp", Vector3(50, 0, -28), Vector3(35, fltTop, -28), 8.0, resMaterial, 0))
	return [Rect2(-35, -37, 70, 18), Rect2(-5, -19, 10, 9), Rect2(35, -32, 15, 8)]


## Random boxes, kept clear of the start, the objective, the terrace and
## each other.
static func _build_boxes(nodParent: Node3D, objReservedArray: Array[Rect2]) -> void:
	var objRectArray: Array[Rect2] = []
	var objRng := RandomNumberGenerator.new()
	objRng.seed = 1337
	var resBoxMaterial := StandardMaterial3D.new()
	resBoxMaterial.albedo_color = Color(0.24, 0.23, 0.25)
	resBoxMaterial.roughness = 0.85
	var vc2Start := Vector2(PLAYER_START.x, PLAYER_START.z)
	var vc2Goal := Vector2(OBJECTIVE.x, OBJECTIVE.z)
	var intTries := 0
	while objRectArray.size() < BOX_COUNT and intTries < 2000:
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
		var strName := "Box%02d" % objRectArray.size()
		nodParent.add_child(_make_box(strName, Vector3(vc2Centre.x, vc3Size.y * 0.5, vc2Centre.y), vc3Size, resBoxMaterial))


static func _build_objective() -> Node3D:
	var nodObjective := Objective.new()
	nodObjective.name = "Objective"
	nodObjective.position = OBJECTIVE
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
	nodBeacon.name = "Beacon"
	nodBeacon.mesh = resCylinder
	nodBeacon.position = Vector3(0, 12, 0)
	nodObjective.add_child(nodBeacon)
	var nodGlow := OmniLight3D.new()
	nodGlow.name = "Glow"
	nodGlow.position = Vector3(0, 3, 0)
	nodGlow.light_color = Color(1.0, 0.5, 0.2)
	nodGlow.light_energy = 3.0
	nodGlow.omni_range = 18.0
	nodObjective.add_child(nodGlow)
	# a flat ring on the ground showing how close you have to get
	var resZoneMaterial := StandardMaterial3D.new()
	resZoneMaterial.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	resZoneMaterial.albedo_color = Color(1.0, 0.55, 0.2)
	var resTorus := TorusMesh.new()
	resTorus.outer_radius = nodObjective.fltReachRadius
	resTorus.inner_radius = nodObjective.fltReachRadius - 0.25
	resTorus.rings = 48
	resTorus.ring_segments = 4
	resTorus.material = resZoneMaterial
	var nodZone := MeshInstance3D.new()
	nodZone.name = "Zone"
	nodZone.mesh = resTorus
	nodZone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nodZone.transform = Transform3D(Basis.from_scale(Vector3(1.0, 0.05, 1.0)), Vector3(0.0, 0.03, 0.0))
	nodObjective.add_child(nodZone)
	return nodObjective


static func _make_box(strName: String, vc3Center: Vector3, vc3Size: Vector3, resMaterial: Material) -> StaticBody3D:
	var nodBody := StaticBody3D.new()
	nodBody.name = strName
	nodBody.position = vc3Center
	var resMesh := BoxMesh.new()
	resMesh.size = vc3Size
	resMesh.material = resMaterial
	var nodMesh := MeshInstance3D.new()
	nodMesh.name = "Mesh"
	nodMesh.mesh = resMesh
	nodBody.add_child(nodMesh)
	var resShape := BoxShape3D.new()
	resShape.size = vc3Size
	var nodCollision := CollisionShape3D.new()
	nodCollision.name = "Collision"
	nodCollision.shape = resShape
	nodBody.add_child(nodCollision)
	return nodBody


## A walkable slope from `low` (on the ground) to `high`. Collision is always
## a smooth ramp so the player and the horde move up it evenly; with
## `steps` > 0 it is drawn as a staircase over that ramp. The steps are
## children of the returned node, so moving it moves them too.
static func _make_slope(strName: String, vc3Low: Vector3, vc3High: Vector3, fltWidth: float, resMaterial: Material, intSteps: int) -> Node3D:
	var nodSlope := Node3D.new()
	nodSlope.name = strName
	var vc3Run := vc3High - vc3Low
	var fltLength := vc3Run.length()
	var trnBasis := Basis.looking_at(vc3Run.normalized(), Vector3.UP)
	var fltThickness := 0.4
	var nodBody := StaticBody3D.new()
	nodBody.name = "Slope"
	nodBody.transform = Transform3D(trnBasis, (vc3Low + vc3High) * 0.5 - trnBasis.y * fltThickness * 0.5)
	var resShape := BoxShape3D.new()
	resShape.size = Vector3(fltWidth, fltThickness, fltLength)
	var nodCollision := CollisionShape3D.new()
	nodCollision.name = "Collision"
	nodCollision.shape = resShape
	nodBody.add_child(nodCollision)
	if intSteps == 0:
		var resMesh := BoxMesh.new()
		resMesh.size = resShape.size
		resMesh.material = resMaterial
		var nodMesh := MeshInstance3D.new()
		nodMesh.name = "Mesh"
		nodMesh.mesh = resMesh
		nodBody.add_child(nodMesh)
	nodSlope.add_child(nodBody)
	if intSteps > 0:
		var vc3Flat := Vector3(vc3Run.x, 0, vc3Run.z)
		var vc3Dir := vc3Flat.normalized()
		var fltDepth := vc3Flat.length() / intSteps
		var vc3Side := Vector3.UP.cross(vc3Dir).normalized()
		for intStep in intSteps:
			var fltStepTop := vc3High.y * float(intStep + 1) / intSteps
			var vc3Mid := vc3Low + vc3Dir * fltDepth * (intStep + 0.5)
			var resMesh := BoxMesh.new()
			resMesh.size = Vector3(fltWidth, fltStepTop, fltDepth)
			resMesh.material = resMaterial
			var nodMesh := MeshInstance3D.new()
			nodMesh.name = "Step%02d" % (intStep + 1)
			nodMesh.mesh = resMesh
			nodMesh.transform = Transform3D(Basis(vc3Side, Vector3.UP, vc3Dir), Vector3(vc3Mid.x, fltStepTop * 0.5, vc3Mid.z))
			nodSlope.add_child(nodMesh)
	return nodSlope
