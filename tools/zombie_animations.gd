class_name ZombieAnimations
extends RefCounted
## Builds the zombie AnimationLibrary (walk, idle, reach) for the shared rig.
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


static func build(skeleton: Skeleton3D, skeleton_path: String) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation(&"walk", _make(skeleton, skeleton_path, WALK_LENGTH, _walk_pose))
	lib.add_animation(&"idle", _make(skeleton, skeleton_path, IDLE_LENGTH, _idle_pose))
	lib.add_animation(&"reach", _make(skeleton, skeleton_path, REACH_LENGTH, _reach_pose))
	return lib


# --- poses: t is 0..1 over one loop; return { bone: delta Basis, "@hips_drop": float } ---

static func _walk_pose(t: float) -> Dictionary:
	var s := sin(t * TAU)
	var c := cos(t * TAU)
	return {
		"Pelvis": _rot(0.0, s * 0.12, 0.0),
		"@hips_drop": absf(c) * 0.035,
		"Thigh_L": _rot(-0.45 * s - 0.05, 0.0, 0.0),
		"Thigh_R": _rot(0.45 * s - 0.05, 0.0, 0.0),
		"calf_l": _rot(0.12 + 0.45 * maxf(0.0, s), 0.0, 0.0),
		"calf_r": _rot(0.12 + 0.45 * maxf(0.0, -s), 0.0, 0.0),
		"spine_01": _rot(0.18, 0.0, s * 0.05),
		"spine_02": _rot(0.1, 0.0, 0.0),
		"head": _rot(0.15, 0.0, 0.28 + c * 0.05),
		"UpperArm_L": _arm_forward(true, 0.12 + s * 0.12),
		"UpperArm_R": _arm_forward(false, 0.05 - s * 0.12),
		"lowerarm_l": _rot(0.2, 0.0, 0.0),
		"lowerarm_r": _rot(0.15, 0.0, 0.0),
		"Hand_L": _rot(0.45, 0.0, 0.0),
		"Hand_R": _rot(0.45, 0.0, 0.0),
	}


static func _idle_pose(t: float) -> Dictionary:
	var s := sin(t * TAU)
	var c := cos(t * TAU)
	return {
		"Pelvis": _rot(0.0, s * 0.05, 0.0),
		"@hips_drop": 0.03,
		"Thigh_L": _rot(-0.08, 0.0, 0.05),
		"Thigh_R": _rot(0.06, 0.0, -0.05),
		"calf_l": _rot(0.15, 0.0, 0.0),
		"calf_r": _rot(0.15, 0.0, 0.0),
		"spine_01": _rot(0.22 + c * 0.03, 0.0, s * 0.06),
		"spine_02": _rot(0.08, 0.0, 0.0),
		"head": _rot(0.25, 0.0, 0.3 + s * 0.08),
		"UpperArm_L": _arm_forward(true, 0.6 + s * 0.05),
		"UpperArm_R": _arm_forward(false, 0.7 - s * 0.05),
		"lowerarm_l": _rot(0.25, 0.0, 0.0),
		"lowerarm_r": _rot(0.25, 0.0, 0.0),
		"Hand_L": _rot(0.5, 0.0, 0.0),
		"Hand_R": _rot(0.5, 0.0, 0.0),
	}


## Lunging with arms raised and grabbing. Also the source of the far poses.
static func _reach_pose(t: float) -> Dictionary:
	var s := sin(t * TAU)
	var c := cos(t * TAU)
	return {
		"Pelvis": _rot(0.0, s * 0.1, 0.0),
		"@hips_drop": 0.05,
		"Thigh_L": _rot(-0.4, 0.0, 0.0),
		"Thigh_R": _rot(0.25, 0.0, 0.0),
		"calf_l": _rot(0.3, 0.0, 0.0),
		"calf_r": _rot(0.35, 0.0, 0.0),
		"spine_01": _rot(0.3, 0.0, s * 0.06),
		"spine_02": _rot(0.12, 0.0, 0.0),
		"head": _rot(-0.05, 0.0, 0.2 * c),
		"UpperArm_L": _arm_forward(true, -0.3 + s * 0.15),
		"UpperArm_R": _arm_forward(false, -0.2 - s * 0.15),
		"lowerarm_l": _rot(0.1, 0.0, 0.0),
		"lowerarm_r": _rot(0.1, 0.0, 0.0),
		"Hand_L": _rot(0.3 + 0.2 * c, 0.0, 0.0),
		"Hand_R": _rot(0.3 - 0.2 * c, 0.0, 0.0),
	}


## Turn a T-pose arm to point forward, then tip it down by `drop` radians
## (negative raises it).
static func _arm_forward(left: bool, drop: float) -> Basis:
	var turn := Basis(Vector3.UP, -PI * 0.5 if left else PI * 0.5)
	return Basis(Vector3.RIGHT, drop) * turn


static func _rot(x: float, y: float, z: float) -> Basis:
	return Basis(Vector3.RIGHT, x) * Basis(Vector3.UP, y) * Basis(Vector3.BACK, z)


# --- conversion -----------------------------------------------------------------

static func _make(skeleton: Skeleton3D, skeleton_path: String, length: float, pose_fn: Callable) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR
	var sample0: Dictionary = pose_fn.call(0.0)
	var tracks := {}
	for bone_name in sample0.keys():
		if String(bone_name).begins_with("@"):
			continue
		var b := skeleton.find_bone(bone_name)
		if b == -1:
			push_warning("ZombieAnimations: rig has no bone named %s" % bone_name)
			continue
		var tr := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(tr, "%s:%s" % [skeleton_path, bone_name])
		tracks[b] = tr
	var root_bone := skeleton.find_bone("Pelvis")
	var pos_track := -1
	if root_bone != -1:
		pos_track = a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(pos_track, "%s:%s" % [skeleton_path, "Pelvis"])

	for k in SAMPLES + 1:
		var t := float(k) / SAMPLES
		var pose: Dictionary = pose_fn.call(fmod(t, 1.0))
		var local := _local_rotations(skeleton, pose)
		for b in tracks:
			a.rotation_track_insert_key(tracks[b], t * length, local[b])
		if pos_track != -1:
			var rest := skeleton.get_bone_rest(root_bone).origin
			a.position_track_insert_key(pos_track, t * length, rest - Vector3(0, pose.get("@hips_drop", 0.0), 0))
	return a


## Apply each bone's model-space delta after its parent has been posed,
## and return the resulting local rotation of every bone.
## For bone b with parent p:  P_b = D_b * P_p * (R_p^-1 * R_b)
## where R are rest global bases, P posed global bases, D the delta.
static func _local_rotations(skeleton: Skeleton3D, pose: Dictionary) -> Dictionary:
	var n := skeleton.get_bone_count()
	var rest_global := []
	var posed_global := []
	rest_global.resize(n)
	posed_global.resize(n)
	var out := {}
	for b in _parents_first(skeleton):
		var p := skeleton.get_bone_parent(b)
		var rest_local: Basis = skeleton.get_bone_rest(b).basis
		var rg: Basis = rest_local if p == -1 else (rest_global[p] as Basis) * rest_local
		rest_global[b] = rg
		var delta: Basis = pose.get(skeleton.get_bone_name(b), Basis.IDENTITY)
		var parent_posed: Basis = Basis.IDENTITY if p == -1 else posed_global[p]
		var parent_rest: Basis = Basis.IDENTITY if p == -1 else rest_global[p]
		var pg: Basis = delta * parent_posed * (parent_rest.inverse() * rg)
		posed_global[b] = pg
		out[b] = (parent_posed.inverse() * pg).orthonormalized().get_rotation_quaternion()
	return out


static func _parents_first(skeleton: Skeleton3D) -> PackedInt32Array:
	var order := PackedInt32Array()
	var pending := []
	for b in skeleton.get_bone_count():
		if skeleton.get_bone_parent(b) == -1:
			pending.append(b)
	while not pending.is_empty():
		var b: int = pending.pop_front()
		order.append(b)
		for c in skeleton.get_bone_children(b):
			pending.append(c)
	return order
