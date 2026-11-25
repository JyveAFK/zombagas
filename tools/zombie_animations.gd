class_name ZombieAnimations
extends RefCounted
## Builds the zombie AnimationLibrary (walk, idle, reach, attack, stagger,
## fallen) for the shared rig. "attack" is only played by the full 3D
## zombies: no sprite bake uses it.
##
## Poses are written as rotations in model space ("swing the left thigh
## forward 0.45 rad", "point the arms forward"), applied on top of the
## rig's rest pose (a T-pose) and converted to each bone's local rotation.
## That keeps them readable and independent of how each bone's axes happen
## to be oriented in the source file.
##
## Model space here is the model's own: it faces +Z, its left is +X, Y is up.
## Rotation signs, for reference:
##   about X, positive tips +Y toward +Z (lean or nod forward) and swings a
##     hanging limb backward; negative swings a hanging limb forward
##   about Y, -PI/2 turns the left arm (+X) to point forward (+Z), +PI/2 the right
##   about Z, positive rolls +Y toward -X (tilt toward the model's right)

const SAMPLES := 16

const WALK_LENGTH := 1.4
const IDLE_LENGTH := 2.4
const REACH_LENGTH := 1.0
## One attack loop: a swipe with the left arm, then one with the right.
const ATTACK_LENGTH := 1.2
const STAGGER_LENGTH := 1.0
const FALLEN_LENGTH := 3.0


static func build(nodSkeleton: Skeleton3D, strSkeletonPath: String) -> AnimationLibrary:
	var resLibrary := AnimationLibrary.new()
	resLibrary.add_animation(&"walk", _make(nodSkeleton, strSkeletonPath, WALK_LENGTH, _walk_pose))
	resLibrary.add_animation(&"idle", _make(nodSkeleton, strSkeletonPath, IDLE_LENGTH, _idle_pose))
	resLibrary.add_animation(&"reach", _make(nodSkeleton, strSkeletonPath, REACH_LENGTH, _reach_pose))
	resLibrary.add_animation(&"attack", _make(nodSkeleton, strSkeletonPath, ATTACK_LENGTH, _attack_pose))
	resLibrary.add_animation(&"stagger", _make(nodSkeleton, strSkeletonPath, STAGGER_LENGTH, _stagger_pose))
	resLibrary.add_animation(&"fallen", _make(nodSkeleton, strSkeletonPath, FALLEN_LENGTH, _fallen_pose))
	return resLibrary


## A bone's local rotations for a pose given as model-space deltas, as
## { bone index: Quaternion } for every bone. Used at runtime by the player.
static func local_rotations(nodSkeleton: Skeleton3D, dicPose: Dictionary) -> Dictionary:
	return _local_rotations(nodSkeleton, dicPose)


# --- poses: t is 0..1 over one loop; return { bone: delta Basis, "@hips_drop": float } ---

static func _walk_pose(fltT: float) -> Dictionary:
	var fltSin := sin(fltT * TAU)
	var fltCos := cos(fltT * TAU)
	return {
		"Pelvis": _rot(0.0, fltSin * 0.12, 0.0),
		"@hips_drop": absf(fltCos) * 0.035,
		"Thigh_L": _rot(-0.45 * fltSin - 0.05, 0.0, 0.0),
		"Thigh_R": _rot(0.45 * fltSin - 0.05, 0.0, 0.0),
		"calf_l": _rot(0.12 + 0.45 * maxf(0.0, fltSin), 0.0, 0.0),
		"calf_r": _rot(0.12 + 0.45 * maxf(0.0, -fltSin), 0.0, 0.0),
		"spine_01": _rot(0.18, 0.0, fltSin * 0.05),
		"spine_02": _rot(0.1, 0.0, 0.0),
		"head": _rot(0.15, 0.0, 0.28 + fltCos * 0.05),
		"UpperArm_L": _arm_forward(true, 0.12 + fltSin * 0.12),
		"UpperArm_R": _arm_forward(false, 0.05 - fltSin * 0.12),
		"lowerarm_l": _rot(0.2, 0.0, 0.0),
		"lowerarm_r": _rot(0.15, 0.0, 0.0),
		"Hand_L": _rot(0.45, 0.0, 0.0),
		"Hand_R": _rot(0.45, 0.0, 0.0),
	}


static func _idle_pose(fltT: float) -> Dictionary:
	var fltSin := sin(fltT * TAU)
	var fltCos := cos(fltT * TAU)
	return {
		"Pelvis": _rot(0.0, fltSin * 0.05, 0.0),
		"@hips_drop": 0.03,
		"Thigh_L": _rot(-0.08, 0.0, 0.05),
		"Thigh_R": _rot(0.06, 0.0, -0.05),
		"calf_l": _rot(0.15, 0.0, 0.0),
		"calf_r": _rot(0.15, 0.0, 0.0),
		"spine_01": _rot(0.22 + fltCos * 0.03, 0.0, fltSin * 0.06),
		"spine_02": _rot(0.08, 0.0, 0.0),
		"head": _rot(0.25, 0.0, 0.3 + fltSin * 0.08),
		"UpperArm_L": _arm_forward(true, 0.6 + fltSin * 0.05),
		"UpperArm_R": _arm_forward(false, 0.7 - fltSin * 0.05),
		"lowerarm_l": _rot(0.25, 0.0, 0.0),
		"lowerarm_r": _rot(0.25, 0.0, 0.0),
		"Hand_L": _rot(0.5, 0.0, 0.0),
		"Hand_R": _rot(0.5, 0.0, 0.0),
	}


## Lunging with arms raised and grabbing. Also the source of the far poses.
static func _reach_pose(fltT: float) -> Dictionary:
	var fltSin := sin(fltT * TAU)
	var fltCos := cos(fltT * TAU)
	return {
		"Pelvis": _rot(0.0, fltSin * 0.1, 0.0),
		"@hips_drop": 0.05,
		"Thigh_L": _rot(-0.4, 0.0, 0.0),
		"Thigh_R": _rot(0.25, 0.0, 0.0),
		"calf_l": _rot(0.3, 0.0, 0.0),
		"calf_r": _rot(0.35, 0.0, 0.0),
		"spine_01": _rot(0.3, 0.0, fltSin * 0.06),
		"spine_02": _rot(0.12, 0.0, 0.0),
		"head": _rot(-0.05, 0.0, 0.2 * fltCos),
		"UpperArm_L": _arm_forward(true, -0.3 + fltSin * 0.15),
		"UpperArm_R": _arm_forward(false, -0.2 - fltSin * 0.15),
		"lowerarm_l": _rot(0.1, 0.0, 0.0),
		"lowerarm_r": _rot(0.1, 0.0, 0.0),
		"Hand_L": _rot(0.3 + 0.2 * fltCos, 0.0, 0.0),
		"Hand_R": _rot(0.3 - 0.2 * fltCos, 0.0, 0.0),
	}


## Clawing at the player once it has hold: the left arm winds up high and
## rakes down and across, then the right does the same, while the other
## arm keeps grabbing forward. The body twists into each swipe and the
## head lunges in to bite. t = 0 and 0.5 are both arms forward, close to
## the reach pose, so the switch from reaching to attacking is soft.
static func _attack_pose(fltT: float) -> Dictionary:
	var vc3Left := _swipe(fltT * 2.0)
	var vc3Right := _swipe(fltT * 2.0 - 1.0)
	var fltStrikeL := _strike(fltT * 2.0)
	var fltStrikeR := _strike(fltT * 2.0 - 1.0)
	var fltStrike := fltStrikeL + fltStrikeR
	var fltWindL := _wind(fltT * 2.0)
	var fltWindR := _wind(fltT * 2.0 - 1.0)
	# twist: positive turns the left shoulder back (wind-up of a left swipe)
	var fltTwist := 0.22 * (fltWindL - fltWindR) - 0.3 * (fltStrikeL - fltStrikeR)
	var fltSin := sin(fltT * TAU * 2.0)
	return {
		"Pelvis": _rot(0.0, fltTwist * 0.4, 0.0),
		"@hips_drop": 0.05 + 0.03 * fltStrike,
		"Thigh_L": _rot(-0.4, 0.0, 0.0),
		"Thigh_R": _rot(0.25, 0.0, 0.0),
		"calf_l": _rot(0.3, 0.0, 0.0),
		"calf_r": _rot(0.35, 0.0, 0.0),
		"spine_01": _rot(0.3 + 0.15 * fltStrike - 0.08 * (fltWindL + fltWindR), fltTwist * 0.5, fltSin * 0.04),
		"spine_02": _rot(0.12 + 0.08 * fltStrike, fltTwist * 0.5, 0.0),
		"head": _rot(-0.05 + 0.3 * fltStrike, 0.0, 0.15 * (fltWindL - fltWindR)),
		"UpperArm_L": Basis(Vector3.UP, vc3Left.y) * _arm_forward(true, vc3Left.x),
		"UpperArm_R": Basis(Vector3.UP, -vc3Right.y) * _arm_forward(false, vc3Right.x),
		"lowerarm_l": _rot(vc3Left.z, 0.0, 0.0),
		"lowerarm_r": _rot(vc3Right.z, 0.0, 0.0),
		"Hand_L": _rot(0.3 + 0.4 * fltStrikeL, 0.0, 0.0),
		"Hand_R": _rot(0.3 + 0.4 * fltStrikeR, 0.0, 0.0),
	}


## One arm's swipe at s = 0..1 (outside that: grabbing forward), as
## Vector3(drop for _arm_forward, turn out to the side, elbow bend).
## Key poses: forward grab -> wound up high and out (0.42) -> raked down
## and across the body (0.6) -> back to the forward grab.
static func _swipe(fltS: float) -> Vector3:
	var vc3Grab := Vector3(-0.25, 0.0, 0.1)
	var vc3Wound := Vector3(-1.4, 0.45, 1.1)
	var vc3Raked := Vector3(0.3, -0.65, 0.2)
	if fltS <= 0.0 or fltS >= 1.0:
		return vc3Grab
	if fltS < 0.42:
		return vc3Grab.lerp(vc3Wound, smoothstep(0.0, 0.42, fltS))
	if fltS < 0.6:
		return vc3Wound.lerp(vc3Raked, smoothstep(0.42, 0.6, fltS))
	return vc3Raked.lerp(vc3Grab, smoothstep(0.6, 1.0, fltS))


## How wound up one swipe is at s (0..1): peaks as the arm is raised.
static func _wind(fltS: float) -> float:
	if fltS <= 0.0 or fltS >= 0.6:
		return 0.0
	if fltS < 0.42:
		return smoothstep(0.0, 0.42, fltS)
	return 1.0 - smoothstep(0.42, 0.6, fltS)


## How hard one swipe is striking at s (0..1): peaks as the claws rake down.
static func _strike(fltS: float) -> float:
	if fltS <= 0.42 or fltS >= 1.0:
		return 0.0
	if fltS < 0.6:
		return smoothstep(0.42, 0.6, fltS)
	return 1.0 - smoothstep(0.6, 1.0, fltS)


## Knocked back by a hit: rocks back on the heels, arms flung up and out,
## head snapped back. Played once from t = 0 to 1 (it is not a loop, but
## starts and ends close to the walk so the blend in and out is soft).
static func _stagger_pose(fltT: float) -> Dictionary:
	var fltHit := sin(fltT * PI)  # 0 -> 1 -> 0 over the reaction
	return {
		"@hips_drop": 0.04 * fltHit,
		"Thigh_L": _rot(-0.3 * fltHit, 0.0, 0.05),
		"Thigh_R": _rot(0.2 * fltHit, 0.0, -0.05),
		"calf_l": _rot(0.2, 0.0, 0.0),
		"calf_r": _rot(0.3 * fltHit + 0.1, 0.0, 0.0),
		"spine_01": _rot(0.18 - 0.45 * fltHit, 0.0, 0.1 * fltHit),
		"spine_02": _rot(0.1 - 0.2 * fltHit, 0.0, 0.0),
		"head": _rot(0.15 - 0.5 * fltHit, 0.0, 0.2),
		"UpperArm_L": _arm_forward(true, 0.12 - 0.9 * fltHit) * Basis(Vector3.UP, 0.6 * fltHit),
		"UpperArm_R": _arm_forward(false, 0.05 - 0.7 * fltHit) * Basis(Vector3.UP, -0.7 * fltHit),
		"lowerarm_l": _rot(0.2, 0.0, 0.0),
		"lowerarm_r": _rot(0.15, 0.0, 0.0),
		"Hand_L": _rot(0.45, 0.0, 0.0),
		"Hand_R": _rot(0.45, 0.0, 0.0),
	}


## Lying on its back (the zombie scene tips the whole model over; this is
## the limbs): arms flopped out above the head, knees up a little, the odd
## twitch so a downed zombie doesn't look like a prop.
static func _fallen_pose(fltT: float) -> Dictionary:
	var fltTwitch := maxf(0.0, sin(fltT * TAU * 2.0)) * 0.15
	return {
		"Thigh_L": _rot(-0.35, 0.0, 0.12),
		"Thigh_R": _rot(-0.1 - fltTwitch, 0.0, -0.18),
		"calf_l": _rot(0.6, 0.0, 0.0),
		"calf_r": _rot(0.25 + fltTwitch, 0.0, 0.0),
		"spine_01": _rot(-0.05, 0.0, 0.0),
		"head": _rot(-0.1, 0.0, 0.35 + fltTwitch * 0.5),
		"UpperArm_L": Basis(Vector3.BACK, 1.2),
		"UpperArm_R": Basis(Vector3.BACK, -0.9 + fltTwitch),
		"lowerarm_l": _rot(0.0, -0.5, 0.0),
		"lowerarm_r": _rot(0.0, 0.4, 0.0),
	}


## Turn a T-pose arm to point forward, then tip it down by `drop` radians
## (negative raises it).
static func _arm_forward(bolLeft: bool, fltDrop: float) -> Basis:
	var trnTurn := Basis(Vector3.UP, -PI * 0.5 if bolLeft else PI * 0.5)
	return Basis(Vector3.RIGHT, fltDrop) * trnTurn


static func _rot(fltX: float, fltY: float, fltZ: float) -> Basis:
	return Basis(Vector3.RIGHT, fltX) * Basis(Vector3.UP, fltY) * Basis(Vector3.BACK, fltZ)


# --- conversion -----------------------------------------------------------------

static func _make(nodSkeleton: Skeleton3D, strSkeletonPath: String, fltLength: float, objPoseFn: Callable) -> Animation:
	var resAnimation := Animation.new()
	resAnimation.length = fltLength
	resAnimation.loop_mode = Animation.LOOP_LINEAR
	var dicSample0: Dictionary = objPoseFn.call(0.0)
	var dicTracks := {}
	for strBoneName in dicSample0.keys():
		if String(strBoneName).begins_with("@"):
			continue
		var intBone := nodSkeleton.find_bone(strBoneName)
		if intBone == -1:
			push_warning("ZombieAnimations: rig has no bone named %s" % strBoneName)
			continue
		var intTrack := resAnimation.add_track(Animation.TYPE_ROTATION_3D)
		resAnimation.track_set_path(intTrack, "%s:%s" % [strSkeletonPath, strBoneName])
		dicTracks[intBone] = intTrack
	var intRootBone := nodSkeleton.find_bone("Pelvis")
	var intPosTrack := -1
	if intRootBone != -1:
		intPosTrack = resAnimation.add_track(Animation.TYPE_POSITION_3D)
		resAnimation.track_set_path(intPosTrack, "%s:%s" % [strSkeletonPath, "Pelvis"])

	for intSample in SAMPLES + 1:
		var fltT := float(intSample) / SAMPLES
		var dicPose: Dictionary = objPoseFn.call(fmod(fltT, 1.0))
		var dicLocal := _local_rotations(nodSkeleton, dicPose)
		for intBone in dicTracks:
			resAnimation.rotation_track_insert_key(dicTracks[intBone], fltT * fltLength, dicLocal[intBone])
		if intPosTrack != -1:
			var vc3Rest := nodSkeleton.get_bone_rest(intRootBone).origin
			resAnimation.position_track_insert_key(intPosTrack, fltT * fltLength, vc3Rest - Vector3(0, dicPose.get("@hips_drop", 0.0), 0))
	return resAnimation


## Apply each bone's model-space delta after its parent has been posed,
## and return the resulting local rotation of every bone.
## For bone b with parent p:  P_b = D_b * P_p * (R_p^-1 * R_b)
## where R are rest global bases, P posed global bases, D the delta.
static func _local_rotations(nodSkeleton: Skeleton3D, dicPose: Dictionary) -> Dictionary:
	var intBoneCount := nodSkeleton.get_bone_count()
	var trnRestGlobalArray := []
	var trnPosedGlobalArray := []
	trnRestGlobalArray.resize(intBoneCount)
	trnPosedGlobalArray.resize(intBoneCount)
	var dicOut := {}
	for intBone in _parents_first(nodSkeleton):
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var trnRestLocal: Basis = nodSkeleton.get_bone_rest(intBone).basis
		var trnRestGlobal: Basis = trnRestLocal if intParent == -1 else (trnRestGlobalArray[intParent] as Basis) * trnRestLocal
		trnRestGlobalArray[intBone] = trnRestGlobal
		var trnDelta: Basis = dicPose.get(nodSkeleton.get_bone_name(intBone), Basis.IDENTITY)
		var trnParentPosed: Basis = Basis.IDENTITY if intParent == -1 else trnPosedGlobalArray[intParent]
		var trnParentRest: Basis = Basis.IDENTITY if intParent == -1 else trnRestGlobalArray[intParent]
		var trnPosedGlobal: Basis = trnDelta * trnParentPosed * (trnParentRest.inverse() * trnRestGlobal)
		trnPosedGlobalArray[intBone] = trnPosedGlobal
		dicOut[intBone] = (trnParentPosed.inverse() * trnPosedGlobal).orthonormalized().get_rotation_quaternion()
	return dicOut


static func _parents_first(nodSkeleton: Skeleton3D) -> PackedInt32Array:
	var intOrderArray := PackedInt32Array()
	var intPendingArray := []
	for intBone in nodSkeleton.get_bone_count():
		if nodSkeleton.get_bone_parent(intBone) == -1:
			intPendingArray.append(intBone)
	while not intPendingArray.is_empty():
		var intBone: int = intPendingArray.pop_front()
		intOrderArray.append(intBone)
		for intChild in nodSkeleton.get_bone_children(intBone):
			intPendingArray.append(intChild)
	return intOrderArray
