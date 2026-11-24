class_name Player
extends CharacterBody3D
## The player (scene: player/player.tscn): a Synty character with a bat,
## an over-the-shoulder camera, WASD movement that slows down when the
## crowd hems you in, and melee combat against the horde.
##
##   Player (CharacterBody3D, this script)
##     CollisionShape3D
##     Visual (turns to face where you move, or where you aim while fighting)
##       Model (player/player_model.tscn, made by tools/player_importer.gd)
##         Skeleton ... Body
##         Bat (placed in the right hand every tick)
##     CameraYaw / CameraPitch / SpringArm3D / Camera3D
##
## Combat (left mouse button):
##   tap   quick swing, alternating forehand and backhand while you keep
##         tapping; staggers up to LIGHT_MAX_TARGETS zombies, kills in about 3
##   hold  wind up a charged swing (CHARGE_TIME to full); release to swing.
##         Heavier the longer you hold: more damage, more zombies, further
##         knock-back, and from HEAVY_KNOCKDOWN_CHARGE up it knocks them down
##   after a well-charged swing (BARGE_MIN_CHARGE), tapping again within
##         the follow-through is a shoulder barge: a short charge forward
##         that bowls over everything in front
## Hits act on the horde's simulation (Horde.hit_arc), so they land on any
## zombie in reach whatever it is drawn as. Knocked zombies plough into the
## ones behind them, so big hits clear lanes through the crowd.
##
## Animation: poses are built in code (PlayerPose) unless clips have been
## assigned to the player with the Animation Manager (bottom panel in the
## editor). Then tagged idle, walk and run clips drive the body, blended by
## speed, and tagged attack clips with a hit time replace the quick swings
## (taking turns through them) and the charged swing (the longest one by
## default, wound up while the button is held). See PlayerClips. The barge
## stays a code pose.

const WALK_SPEED := 5.0
const SPRINT_SPEED := 8.0
const ACCEL := 25.0
const GRAVITY := 20.0
const MOUSE_SENSITIVITY := 0.0025
## Metres per stride of the run cycle.
const STRIDE_LENGTH := 1.7

const ACT_NONE := 0
const ACT_LIGHT := 1
const ACT_CHARGE := 2
const ACT_HEAVY := 3
const ACT_BARGE := 4

## Seconds the button must be held before a press becomes a charge.
const HOLD_THRESHOLD := 0.18
const CHARGE_TIME := 0.9
## A tap within this many seconds of the last quick swing ending swings
## back the other way.
const COMBO_WINDOW := 0.35

## Quick swing timeline (seconds from the start of the swing).
const LIGHT_HIT_TIME := 0.13
const LIGHT_CHAIN_TIME := 0.24  # the next queued swing can start from here
const LIGHT_END := 0.5
const LIGHT_RANGE := 2.3
const LIGHT_HALF_ANGLE := 1.15
const LIGHT_DAMAGE := 40.0
const LIGHT_KNOCKBACK := 3.5
const LIGHT_MAX_TARGETS := 3

## Charged swing timeline, from release.
const HEAVY_HIT_TIME := 0.09
const HEAVY_FREE_TIME := 0.5  # can act again from here
const HEAVY_END := 0.85
const HEAVY_RANGE := 2.6
const HEAVY_HALF_ANGLE := 1.4
const HEAVY_DAMAGE_MIN := 45.0
const HEAVY_DAMAGE_MAX := 120.0
const HEAVY_KNOCKBACK_MIN := 4.0
const HEAVY_KNOCKBACK_MAX := 11.0
const HEAVY_TARGETS_MIN := 3
const HEAVY_TARGETS_MAX := 8
const HEAVY_KNOCKDOWN_CHARGE := 0.35
const HEAVY_LUNGE_SPEED := 3.0

## Shoulder barge, offered after a charged swing of at least BARGE_MIN_CHARGE.
const BARGE_MIN_CHARGE := 0.5
const BARGE_WINDOW_START := 0.25
const BARGE_WINDOW_END := 1.1
const BARGE_DASH_START := 0.06
const BARGE_DASH_END := 0.42
const BARGE_SPEED := 8.5
const BARGE_HIT_TIMES := [0.12, 0.24, 0.36]
const BARGE_END := 0.75
const BARGE_RANGE := 1.7
const BARGE_HALF_ANGLE := 1.0
const BARGE_DAMAGE := 12.0
const BARGE_KNOCKBACK := 7.0
const BARGE_MAX_TARGETS := 6

## How far into each action the player still faces the camera after it.
const COMBAT_FACING_TIME := 1.2

@export_group("Animation clips")
## The AnimationPlayer holding the clips assigned with the Animation
## Manager. With none (or no tagged clips in it) the code poses are used.
@export var nodClipPlayer: AnimationPlayer
## Clip names to use; empty = the first clip tagged with that type.
@export var strIdleClip := ""
@export var strWalkClip := ""
@export var strRunClip := ""
## Tagged attack clips with a hit time replace the quick swing. Empty =
## take turns through all of them; a name = only that one. Switch them off
## with bolUseAttackClip.
@export var strAttackClip := ""
@export var bolUseAttackClip := true
## Attack clip playback speed (Mixamo swings are often slow for a game).
@export_range(0.5, 3.0, 0.05) var fltAttackClipRate := 1.4
## The attack clip the charged (hold) swing winds up: empty = the one with
## the longest wind-up (latest hit time). Switch off with bolUseHeavyClip
## to keep the code wind-up pose.
@export var strHeavyClip := ""
@export var bolUseHeavyClip := true
## How fast the charged swing's clip plays once the button is let go.
@export_range(0.5, 4.0, 0.05) var fltHeavyClipRate := 1.8
## Most a walk or run clip is sped up to keep up with the player before
## the feet start to slide.
@export_range(1.0, 3.0, 0.05) var fltClipRateMax := 1.6
## Which way the bat points from the right hand while an attack clip plays,
## as a direction in the rig's rest pose (Z = the way the model faces).
@export var vc3ClipBatAxis := Vector3(0.0, 0.0, 1.0)
## How much the idle clip moves the right (bat) arm when standing still:
## 1 = the idle plays as authored with the bat in the hand, 0 = the code
## carry pose (bat held in front of the chest).
@export_range(0.0, 1.0, 0.05) var fltIdleClipRightArm := 1.0
## Which way the bat points from the right hand during the idle clip, as a
## direction in the rig's rest pose (like vc3ClipBatAxis, kept separate so
## the idle grip can be tuned without changing the attack).
@export var vc3IdleBatAxis := Vector3(0.0, 0.0, 1.0)
@export_group("")

## 0 = free, 1 = fully hemmed in. Written every frame by the horde.
var fltCrowdDrag := 0.0
## Zombies currently grabbing at the player, written by the horde. A hook
## for later (damage, shaking them off); for now they just slow you down.
var intGrabbers := 0
## The horde to hit. Set by main.gd.
var nodHorde: Horde
## Stats for the HUD and tests.
var intSwings := 0
var intHitsLanded := 0

@onready var nodVisual: Node3D = $Visual
@onready var nodModel: Node3D = $Visual/Model
@onready var nodCamera: Camera3D = $CameraYaw/CameraPitch/SpringArm3D/Camera3D
@onready var _nodYaw: Node3D = $CameraYaw
@onready var _nodPitch: Node3D = $CameraYaw/CameraPitch
@onready var _nodArm: SpringArm3D = $CameraYaw/CameraPitch/SpringArm3D

var nodSkeleton: Skeleton3D
var nodBat: Node3D
var objPose: PlayerPose
## Tagged clips layered over the code poses (null when there are none).
var objClips: PlayerClips
var _intHand := -1
var _intForearm := -1

var _intAction := ACT_NONE
var _fltActionTime := 0.0
var _dicFrom: Dictionary = PlayerPose.CARRY
var _dicUpper: Dictionary = PlayerPose.CARRY
var _bolForehand := true
var _fltCharge := 0.0
var _intHitsDone := 0
var _fltSinceLight := 99.0
var _fltSinceAction := 99.0
var _fltAimYaw := 0.0
var _fltHitStop := 0.0
var _fltShake := 0.0
var _bolWasHeld := false
var _bolPressPending := false
var _fltHeldTime := 0.0
var _fltRunPhase := 0.0
var _fltRun := 0.0
var _fltArmSwing := 1.0
var _fltGroundSpeed := 0.0
## 1 while fighting: the code pose takes the spine back from the clips.
var _fltFightLayer := 0.0
## Quick swing timeline in use: from the attack clip, or the constants.
var _fltLightHit := LIGHT_HIT_TIME
var _fltLightChain := LIGHT_CHAIN_TIME
var _fltLightEnd := LIGHT_END
## Charged swing timeline in use: from the clip, or the constants.
var _fltHeavyHit := HEAVY_HIT_TIME
var _fltHeavyFree := HEAVY_FREE_TIME
var _fltHeavyEnd := HEAVY_END
## Which attack clip the next quick swing plays (they take turns).
var _intAttackTurn := 0
var _trnHandRest := Basis.IDENTITY
## When true, attack input comes from bolTestAttackHeld instead of the mouse.
var bolTestInput := false
var bolTestAttackHeld := false


func _ready() -> void:
	_nodArm.add_excluded_object(get_rid())
	nodCamera.make_current()
	var nodFoundArray := nodModel.find_children("*", "Skeleton3D", true, false)
	if nodFoundArray.is_empty():
		push_error("Player model has no Skeleton3D; run tools/import_player_cli.gd")
		return
	nodSkeleton = nodFoundArray[0] as Skeleton3D
	objPose = PlayerPose.new(nodSkeleton)
	_intHand = objPose.bone("hand_r")
	_intForearm = objPose.bone("lowerarm_r")
	nodBat = nodModel.get_node_or_null("Bat") as Node3D
	if nodBat == null:
		nodBat = make_bat()
		nodModel.add_child(nodBat)
	_fltAimYaw = _nodYaw.rotation.y
	_setup_clips()
	_update_pose(0.0)


func _setup_clips() -> void:
	if nodClipPlayer == null:
		nodClipPlayer = get_node_or_null("Animations") as AnimationPlayer
	if nodClipPlayer == null:
		return
	var objFound := PlayerClips.new(nodClipPlayer, nodSkeleton, {
		"idle": strIdleClip, "walk": strWalkClip, "run": strRunClip, "attack": strAttackClip if bolUseAttackClip else "-",
		"heavy": strHeavyClip if bolUseHeavyClip else "-",
	})
	if not objFound.has_any():
		return
	objClips = objFound
	objClips.fltRateMax = fltClipRateMax
	if _intHand != -1:
		_trnHandRest = nodSkeleton.get_bone_global_rest(_intHand).basis.orthonormalized()
	print("Player clips: ", objClips.summary())


## A placeholder baseball bat: a tapered wooden cylinder whose +Y runs from
## the grip (origin) to the tip.
static func make_bat() -> Node3D:
	var nodBatRoot := Node3D.new()
	nodBatRoot.name = "Bat"
	var resMesh := CylinderMesh.new()
	resMesh.top_radius = 0.037
	resMesh.bottom_radius = 0.016
	resMesh.height = 0.86
	resMesh.radial_segments = 10
	resMesh.rings = 1
	var resMaterial := StandardMaterial3D.new()
	resMaterial.albedo_color = Color(0.52, 0.36, 0.22)
	resMaterial.roughness = 0.7
	resMesh.material = resMaterial
	var nodMesh := MeshInstance3D.new()
	nodMesh.name = "BatMesh"
	nodMesh.mesh = resMesh
	nodMesh.position.y = 0.86 * 0.5 - 0.1  # a hand's width of handle below the grip
	nodBatRoot.add_child(nodMesh)
	return nodBatRoot


## The bat's transform in the model's space: grip at vc3Grip, pointing along vc3Dir.
static func bat_transform(vc3Grip: Vector3, vc3Dir: Vector3) -> Transform3D:
	var vc3Y := vc3Dir.normalized()
	var vc3Side := Vector3.UP if absf(vc3Y.y) < 0.9 else Vector3.BACK
	var vc3X := vc3Side.cross(vc3Y).normalized()
	return Transform3D(Basis(vc3X, vc3Y, vc3X.cross(vc3Y)), vc3Grip)


func _unhandled_input(objEvent: InputEvent) -> void:
	if objEvent is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var objMotion := objEvent as InputEventMouseMotion
		_nodYaw.rotate_y(-objMotion.relative.x * MOUSE_SENSITIVITY)
		_nodPitch.rotation.x = clampf(_nodPitch.rotation.x - objMotion.relative.y * MOUSE_SENSITIVITY, -1.2, 0.7)
	elif objEvent is InputEventMouseButton and objEvent.is_pressed() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()  # the click that grabs the mouse isn't a swing
	elif objEvent.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(fltDelta: float) -> void:
	_update_combat(fltDelta)

	var vc2Input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var vc3Dir := _nodYaw.global_basis * Vector3(vc2Input.x, 0.0, vc2Input.y)
	vc3Dir.y = 0.0
	vc3Dir = vc3Dir.normalized() * minf(vc2Input.length(), 1.0)
	var bolSprint := Input.is_action_pressed("sprint") and _intAction == ACT_NONE
	var fltTopSpeed := SPRINT_SPEED if bolSprint else WALK_SPEED
	fltTopSpeed *= _action_speed_scale()
	fltTopSpeed *= 1.0 - 0.75 * fltCrowdDrag
	fltTopSpeed *= 1.0 - 0.08 * mini(intGrabbers, 5)
	var vc3Target := vc3Dir * fltTopSpeed
	var vc3Forward := -nodVisual.global_basis.z
	if _intAction == ACT_BARGE and _fltActionTime >= BARGE_DASH_START and _fltActionTime < BARGE_DASH_END:
		vc3Target = vc3Forward * BARGE_SPEED * (1.0 - 0.5 * fltCrowdDrag)
	elif _intAction == ACT_HEAVY and _fltActionTime < 0.15:
		vc3Target += vc3Forward * HEAVY_LUNGE_SPEED * _fltCharge
	var fltAccel := ACCEL * (3.0 if _intAction == ACT_BARGE else 1.0)
	var vc3Horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(vc3Target, fltAccel * fltDelta)
	velocity.x = vc3Horizontal.x
	velocity.z = vc3Horizontal.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * fltDelta
	move_and_slide()

	# Facing: while fighting, where the camera looks (locked for the big
	# committed moves); otherwise where we're going.
	var fltSpeed := Vector2(velocity.x, velocity.z).length()
	if _intAction == ACT_HEAVY or _intAction == ACT_BARGE:
		nodVisual.rotation.y = lerp_angle(nodVisual.rotation.y, _fltAimYaw, minf(1.0, fltDelta * 25.0))
	elif _intAction != ACT_NONE or _fltSinceAction < COMBAT_FACING_TIME:
		nodVisual.rotation.y = lerp_angle(nodVisual.rotation.y, _nodYaw.rotation.y, minf(1.0, fltDelta * 18.0))
	elif vc3Horizontal.length_squared() > 0.2:
		nodVisual.rotation.y = lerp_angle(nodVisual.rotation.y, atan2(-vc3Horizontal.x, -vc3Horizontal.z), minf(1.0, fltDelta * 12.0))

	_fltGroundSpeed = fltSpeed
	_fltRun = move_toward(_fltRun, clampf(fltSpeed / WALK_SPEED, 0.0, 1.0), fltDelta * 6.0)
	_fltRunPhase = fposmod(_fltRunPhase + fltSpeed * fltDelta / STRIDE_LENGTH, 1.0)
	_update_pose(fltDelta)


func _process(fltDelta: float) -> void:
	# camera shake on solid hits
	_fltShake = maxf(_fltShake - fltDelta * 1.5, 0.0)
	var fltAmount := _fltShake * _fltShake
	nodCamera.h_offset = (randf() - 0.5) * fltAmount * 0.25
	nodCamera.v_offset = (randf() - 0.5) * fltAmount * 0.25


func _attack_held() -> bool:
	if bolTestInput:
		return bolTestAttackHeld
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("attack")


func _action_speed_scale() -> float:
	match _intAction:
		ACT_LIGHT:
			return 0.75
		ACT_CHARGE:
			return 0.5
		ACT_HEAVY:
			return 0.3
	return 1.0


# --- combat ----------------------------------------------------------------------

func _update_combat(fltDelta: float) -> void:
	var bolHeld := _attack_held()
	var bolPressed := bolHeld and not _bolWasHeld
	_bolWasHeld = bolHeld
	_fltHeldTime = _fltHeldTime + fltDelta if bolHeld else 0.0
	_fltSinceLight += fltDelta
	_fltSinceAction += fltDelta

	if bolPressed:
		if _barge_ready():
			_start(ACT_BARGE)
			_bolPressPending = false
		else:
			_bolPressPending = true

	# hit-stop: the swing freezes for a moment when it connects
	if _fltHitStop > 0.0:
		_fltHitStop -= fltDelta
	elif _intAction != ACT_NONE:
		_fltActionTime += fltDelta

	match _intAction:
		ACT_LIGHT:
			if _intHitsDone == 0 and _fltActionTime >= (_fltLightHit if _bolForehand else _fltLightHit - 0.01):
				_intHitsDone = 1
				_hit(LIGHT_RANGE, LIGHT_HALF_ANGLE, {
					"damage": LIGHT_DAMAGE, "knockback": LIGHT_KNOCKBACK,
					"sideways": 0.6 if _bolForehand else -0.6, "knockdown": false,
					"max_targets": LIGHT_MAX_TARGETS,
				}, 0.05, 0.35)
			if _fltActionTime >= _fltLightEnd:
				_finish()
		ACT_CHARGE:
			_fltCharge = clampf(_fltActionTime / CHARGE_TIME, 0.0, 1.0)
			if objClips:
				objClips.wind_attack(_fltCharge)
			if not bolHeld:
				_start(ACT_HEAVY)
		ACT_HEAVY:
			if _intHitsDone == 0 and _fltActionTime >= _fltHeavyHit:
				_intHitsDone = 1
				_hit(HEAVY_RANGE, HEAVY_HALF_ANGLE, {
					"damage": lerpf(HEAVY_DAMAGE_MIN, HEAVY_DAMAGE_MAX, _fltCharge),
					"knockback": lerpf(HEAVY_KNOCKBACK_MIN, HEAVY_KNOCKBACK_MAX, _fltCharge),
					"sideways": 0.5, "knockdown": _fltCharge >= HEAVY_KNOCKDOWN_CHARGE,
					"max_targets": int(round(lerpf(HEAVY_TARGETS_MIN, HEAVY_TARGETS_MAX, _fltCharge))),
				}, 0.06 + 0.05 * _fltCharge, 0.5 + 0.5 * _fltCharge)
			if _fltActionTime >= _fltHeavyEnd:
				_finish()
		ACT_BARGE:
			if _intHitsDone < BARGE_HIT_TIMES.size() and _fltActionTime >= BARGE_HIT_TIMES[_intHitsDone]:
				_intHitsDone += 1
				_hit(BARGE_RANGE, BARGE_HALF_ANGLE, {
					"damage": BARGE_DAMAGE, "knockback": BARGE_KNOCKBACK, "sideways": 0.0,
					"knockdown": true, "max_targets": BARGE_MAX_TARGETS,
				}, 0.04, 0.45)
			if _fltActionTime >= BARGE_END:
				_finish()

	# Start what a pending press asks for, once we're free to.
	if _bolPressPending and _can_act():
		if not bolHeld:
			_start(ACT_LIGHT)
			_bolPressPending = false
		elif _fltHeldTime >= HOLD_THRESHOLD:
			_start(ACT_CHARGE)
			_bolPressPending = false


func _can_act() -> bool:
	match _intAction:
		ACT_NONE:
			return true
		ACT_LIGHT:
			return _fltActionTime >= _fltLightChain
		ACT_HEAVY:
			return _fltActionTime >= _fltHeavyFree
	return false


func _barge_ready() -> bool:
	if _intAction != ACT_HEAVY or _fltCharge < BARGE_MIN_CHARGE:
		return false
	# from just after the hit (a clip's hit can come later than the code swing's)
	var fltStart := maxf(BARGE_WINDOW_START, _fltHeavyHit + 0.15)
	return _fltActionTime >= fltStart and _fltActionTime <= maxf(BARGE_WINDOW_END, fltStart + 0.6)


func _start(intAction: int) -> void:
	if intAction == ACT_LIGHT:
		var bolCombo := _intAction == ACT_LIGHT or _fltSinceLight < COMBO_WINDOW
		_bolForehand = not _bolForehand if bolCombo else true
		_fltLightHit = LIGHT_HIT_TIME
		_fltLightChain = LIGHT_CHAIN_TIME
		_fltLightEnd = LIGHT_END
		_intAttackTurn = _intAttackTurn + 1 if bolCombo else 0
		var dicClip := objClips.start_attack(_intAttackTurn, fltAttackClipRate) if objClips else {}
		if not dicClip.is_empty():
			# the clip sets the timing; the next swing can start once this one has hit
			_fltLightHit = dicClip.hit
			_fltLightEnd = dicClip.end
			_fltLightChain = minf(dicClip.hit + 0.1, dicClip.end)
			_bolForehand = true
	elif intAction == ACT_CHARGE:
		if objClips:
			objClips.stop_attack()
			objClips.start_wind()
	elif intAction == ACT_HEAVY:
		_fltHeavyHit = HEAVY_HIT_TIME
		_fltHeavyFree = HEAVY_FREE_TIME
		_fltHeavyEnd = HEAVY_END
		var dicClip := objClips.release_attack(fltHeavyClipRate) if objClips else {}
		if not dicClip.is_empty():
			_fltHeavyHit = dicClip.hit
			_fltHeavyEnd = maxf(dicClip.end, dicClip.hit + 0.05)
			_fltHeavyFree = minf(dicClip.hit + 0.35, _fltHeavyEnd)
	elif objClips:
		objClips.stop_attack()
	if intAction != ACT_HEAVY:
		_fltCharge = 0.0 if intAction != ACT_BARGE else _fltCharge
	_intAction = intAction
	_fltActionTime = 0.0
	_intHitsDone = 0
	_fltHitStop = 0.0
	_dicFrom = _dicUpper
	_fltSinceAction = 0.0
	if intAction != ACT_CHARGE:
		intSwings += 1
	# aim where the camera looks
	_fltAimYaw = _nodYaw.rotation.y


func _finish() -> void:
	if _intAction == ACT_LIGHT:
		_fltSinceLight = 0.0
	_intAction = ACT_NONE
	_fltActionTime = 0.0
	_fltSinceAction = 0.0
	_dicFrom = _dicUpper


func _hit(fltRange: float, fltHalfAngle: float, dicHit: Dictionary, fltStop: float, fltShake: float) -> void:
	if nodHorde == null:
		return
	var vc3Forward := -nodVisual.global_basis.z
	var vc2Forward := Vector2(vc3Forward.x, vc3Forward.z)
	var intHits := nodHorde.hit_arc(global_position + vc3Forward * 0.1, vc2Forward, fltRange, fltHalfAngle, dicHit)
	intHitsLanded += intHits
	if intHits > 0:
		_fltHitStop = fltStop
		_fltShake = maxf(_fltShake, fltShake)


# --- pose ------------------------------------------------------------------------

func _update_pose(fltDelta: float) -> void:
	if objPose == null:
		return
	_dicUpper = _sample_upper()
	_fltArmSwing = move_toward(_fltArmSwing, 1.0 if _intAction == ACT_NONE else 0.0, fltDelta * 5.0)
	objPose.apply(_dicUpper, _fltRunPhase, _fltRun, _fltArmSwing)
	var vc3BatDir := objPose.vc3BatDir
	if objClips:
		var bolFighting := _intAction != ACT_NONE or _fltSinceAction < 0.3
		_fltFightLayer = move_toward(_fltFightLayer, 1.0 if bolFighting else 0.0, fltDelta * 6.0)
		objClips.advance(fltDelta, _fltGroundSpeed)
		objClips.apply(1.0, 1.0 - _fltFightLayer, _fltArmSwing, (1.0 - _fltFightLayer) * fltIdleClipRightArm, _dicUpper.crouch)
		# the bat follows the hand wherever a clip moves the right arm
		var fltAttack := objClips.attack_weight()
		var fltIdleArm := objClips.arm_r_weight()
		if (fltAttack > 0.0 or fltIdleArm > 0.0) and _intHand != -1:
			# the hand's turn from rest, applied to the grip axis
			var trnTurn := nodSkeleton.get_bone_global_pose(_intHand).basis.orthonormalized() * _trnHandRest.inverse()
			if fltIdleArm > 0.0:
				vc3BatDir = vc3BatDir.slerp((trnTurn * vc3IdleBatAxis).normalized(), fltIdleArm)
			if fltAttack > 0.0:
				vc3BatDir = vc3BatDir.slerp((trnTurn * vc3ClipBatAxis).normalized(), fltAttack)
	# bat in the right hand: the grip is a little past the wrist
	var vc3Wrist := nodSkeleton.get_bone_global_pose(_intHand).origin
	var vc3Forearm := nodSkeleton.get_bone_global_pose(_intForearm).origin if _intForearm != -1 else vc3Wrist
	var vc3Grip := vc3Wrist + (vc3Wrist - vc3Forearm).normalized() * 0.07
	nodBat.transform = nodSkeleton.transform * bat_transform(vc3Grip, vc3BatDir)


func _sample_upper() -> Dictionary:
	var fltT := _fltActionTime
	match _intAction:
		ACT_LIGHT:
			if _bolForehand:
				return _timeline(fltT, [0.0, _dicFrom, 0.07, PlayerPose.LIGHT_WINDUP, 0.15, PlayerPose.LIGHT_CONTACT,
						0.23, PlayerPose.LIGHT_FOLLOW, 0.3, PlayerPose.LIGHT_FOLLOW, LIGHT_END, PlayerPose.CARRY])
			return _timeline(fltT, [0.0, _dicFrom, 0.06, PlayerPose.LIGHT_FOLLOW, 0.14, PlayerPose.BACK_CONTACT,
					0.22, PlayerPose.LIGHT_WINDUP, 0.29, PlayerPose.LIGHT_WINDUP, LIGHT_END, PlayerPose.CARRY])
		ACT_CHARGE:
			var dicPose := _timeline(fltT, [0.0, _dicFrom, 0.25, PlayerPose.HEAVY_WINDUP]).duplicate()
			# straining at full charge
			if _fltCharge >= 1.0:
				dicPose.twist += sin(fltT * 60.0) * 0.015
				dicPose.bat_pitch += sin(fltT * 47.0) * 0.02
			return dicPose
		ACT_HEAVY:
			return _timeline(fltT, [0.0, _dicFrom, 0.11, PlayerPose.HEAVY_CONTACT, 0.28, PlayerPose.HEAVY_FOLLOW,
					0.45, PlayerPose.HEAVY_FOLLOW, HEAVY_END, PlayerPose.CARRY])
		ACT_BARGE:
			return _timeline(fltT, [0.0, _dicFrom, 0.1, PlayerPose.BARGE, 0.45, PlayerPose.BARGE, BARGE_END, PlayerPose.CARRY])
	return _timeline(_fltSinceAction, [0.0, _dicFrom, 0.25, PlayerPose.CARRY])


## Pose along a timeline [time, pose, time, pose, ...], eased per segment.
static func _timeline(fltT: float, objKeyArray: Array) -> Dictionary:
	var intLast := objKeyArray.size() - 2
	if fltT <= objKeyArray[0]:
		return objKeyArray[1]
	for intKey in range(0, intLast, 2):
		var fltStart: float = objKeyArray[intKey]
		var fltEnd: float = objKeyArray[intKey + 2]
		if fltT < fltEnd:
			var fltU := (fltT - fltStart) / maxf(fltEnd - fltStart, 0.0001)
			return PlayerPose.blend(objKeyArray[intKey + 1], objKeyArray[intKey + 3], smoothstep(0.0, 1.0, fltU))
	return objKeyArray[intLast + 1]


## For the HUD: 0..1 charge while winding up, else -1.
func charge_shown() -> float:
	return _fltCharge if _intAction == ACT_CHARGE else -1.0
