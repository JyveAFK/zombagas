class_name Horde
extends Node3D
## The zombie crowd: simulation plus three render tiers.
##
## Zombies are plain data in packed arrays, not nodes, so hundreds cost little.
## Each frame:
##   1. Simulate: follow the flow field (or wander if the player is far),
##      push apart from neighbours, slide along obstacles. Zombies beyond
##      fltThinkLessRadius only think every 4th frame, at 4x the timestep.
##   2. Pick a tier by distance from the camera:
##        near  -> full 3D zombie.tscn from a fixed pool (closest intNearCap)
##        mid   -> flipbook billboard, one MultiMesh
##        far   -> one triangle carrying a posed zombie image, top gently
##                 swaying, one MultiMesh
## All tiers share the same position, heading, walk phase, model and tint
## seed, so a zombie keeps its look and stride when it changes tier. Sprites
## come from SpriteBaker: one texture-array layer per model.
##
## Bosses: the first intBossCount zombies are big ones from resBossRoster
## (models in zombies/models/bosses/). They are drawn bigger (fltBossScale),
## take more hits, shrug off knockback and heal the player when killed.
## Their sprites come from their own bake (SpriteBaker "Bake bosses", larger
## cells) and their own billboard and far-triangle MultiMeshes. While the
## boss roster is empty they use the normal zombie models, scaled up.

const MAX_ZOMBIES := 4000
const MAX_NEAR := 128
## Floats per MultiMesh instance: 12 for the 3x4 transform, 4 custom data.
const STRIDE := 16
const INDEX_BITS := 20
const INDEX_MASK := (1 << INDEX_BITS) - 1
## Must be at least twice the largest separation radius.
const HASH_CELL := 2.2
const MAX_NEIGHBOURS := 8
## How many zombies a hash cell (2.2 m square) may hold before others queue
## outside it. 4 keeps roughly the near spacing; further out allows denser.
const CELL_CAP_CLOSE := 3
const CELL_CAP_MID := 5
## Separation: overlaps up to SEPARATION_SLACK metres are left alone, deeper
## ones ease apart at SEPARATION_RATE m/s per metre of overlap, at most
## SEPARATION_MAX_SPEED. The player's shove works the same way, faster.
const SEPARATION_SLACK := 0.06
const SEPARATION_RATE := 8.0
const SEPARATION_MAX_SPEED := 2.5
const SHOVE_RATE := 12.0
const SHOVE_MAX_SPEED := 4.0
## How quickly (per second) a zombie's velocity follows what it wants.
const VELOCITY_RESPONSE := 5.0

const ZOMBIE_SCENE := preload("res://zombies/zombie.tscn")

## Dithered cross-fades between tiers (no alpha blending, see
## shaders/zombie_dither.gdshaderinc), timed by fltNearFadeTime and
## fltMidFadeBand. The sprite shaders get the share of pixels to
## leave out in the fraction of the model index (custom data b), scaled by
## DROP_SCALE so it never reaches the next whole number.
const DROP_SCALE := 0.998
## Blob shadows: a soft dark disc on the ground under every zombie, all in
## one MultiMesh. Zombies cast no real shadows.
const BLOB_SIZE := 1.2
const BLOB_STRIDE := 12

const STATE_IDLE := 0
const STATE_CHASE := 1
## Hit reactions (see hit_arc). States from STATE_STAGGER up are "knocked":
## the zombie stops thinking and slides with the hit, and fltStateTimeArray
## counts the seconds since the hit. From STATE_DOWN up it is lying on the
## ground: standing zombies walk over it and nothing can hit it.
const STATE_STAGGER := 2
const STATE_DOWN := 3
const STATE_DEAD := 4

## Hit reaction timings, in seconds.
const STAGGER_TIME := 0.55
const FALL_TIME := 0.4
## Downed zombies lie this long (plus up to DOWN_VARIATION), then get up
## over the last GETUP_TIME of it.
const DOWN_TIME := 2.2
const DOWN_VARIATION := 1.2
const GETUP_TIME := 0.8
## Corpses lie for fltCorpseTime (default CORPSE_TIME), sink into the ground
## over SINK_TIME, and then either come back as a fresh zombie somewhere out
## of sight or, with bolStayDead, leave the horde for good.
const CORPSE_TIME := 6.0
const SINK_TIME := 1.5
const RESPAWN_MIN_DISTANCE := 45.0
const ZOMBIE_HEALTH := 100.0
## Knocked zombies slow down at this rate (m/s per second, more on the ground).
const KNOCK_FRICTION := 7.0
const KNOCK_FRICTION_DOWN := 11.0
## A knocked zombie moving faster than KNOCK_TRANSFER_MIN m/s that runs into
## another passes on this share of its speed (and keeps the rest), so a big
## hit ploughs a lane through the crowd. A zombie bumped harder than
## KNOCK_STAGGER_MIN m/s staggers too.
const KNOCK_TRANSFER := 0.5
const KNOCK_TRANSFER_MIN := 1.6
const KNOCK_STAGGER_MIN := 2.4
## Chasing zombies within fltStopDistance + GRAB_MARGIN of the player reach
## for them; after GRAB_DELAY seconds there they count as grabbing (see
## intGrabbing). Grabbing zombies drain the player's health and, in 3D,
## claw at them (see fltAttackSpeed).
const GRAB_MARGIN := 0.35
const GRAB_DELAY := 0.6
## Billboards of lying zombies get this frame index, which the billboard
## shader draws flat on the ground (zombie_billboard.gdshader).
const LYING_FRAME := 1000.0
## Lying zombies count as this many metres closer when the 3D bodies are
## handed out, so they get one before standing zombies at the same distance.
const LYING_NEAR_BONUS := 4.0
const TIER_NEAR := 0
const TIER_MID := 1
const TIER_FAR := 2
## Room in the boss billboard and far-triangle buffers.
const MAX_BOSSES := 64
## How many metres further out a boss's body reaches per unit of size above
## a normal zombie: it stops, grabs and gets hit that much further away.
const BOSS_REACH_PER_SIZE := 0.4
## Bosses count as this many metres closer when the 3D bodies are handed
## out: a big zombie as a flat sprite stands out more than a small one.
const BOSS_NEAR_BONUS := 4.0

## A boss was killed at vc3Position, and the player got fltHealed health.
signal boss_killed(vc3Position: Vector3, fltHealed: float)

@export_group("Links")
## The player the horde chases. main.gd fills this in if it's left empty.
@export var nodPlayer: Node3D
## The camera that picks the render tiers. Empty uses the player's camera.
@export var nodCamera: Camera3D
## Every box collision shape under this node blocks the zombies' paths
## (main.tscn: Level/Obstacles). Read once at startup.
@export var nodObstacles: Node3D

@export_group("Crowd")
@export var intInitialCount := 600
## The zombies live in a square this many metres from the centre each way.
@export var fltArenaHalf := 80.0
## The zombie models to spawn. Each zombie picks one at random.
@export var resRoster: ZombieRoster = preload("res://zombies/zombie_roster.tres")
@export_group("Level of detail")
## A zombie that comes within this many metres of the camera swaps to a
## full 3D body...
@export var fltNearRadius := 9.0
## ...and only swaps back to a billboard once it is further than this, so
## zombies hovering at the edge don't flip back and forth.
@export var fltNearExitRadius := 11.0
## Never more than this many 3D zombies at once (the closest ones win).
@export var intNearCap := 32
## When the cap is full, a zombie that already has a 3D body counts as this
## many metres closer than it is, so a newcomer only takes its place when it
## is clearly nearer. Stops two zombies at about the same distance from
## trading the last 3D body every frame.
@export var fltNearCapMargin := 1.5
## Beyond this a zombie is a far triangle instead of a flipbook sprite.
@export var fltMidRadius := 55.0
## A zombie entering or leaving the 3D range is drawn as both body and
## billboard for this many seconds, dithering from one to the other.
@export var fltNearFadeTime := 0.25
## Between fltMidRadius and fltMidRadius + this many metres a zombie is drawn
## as both billboard and far triangle, dithering from one to the other.
@export var fltMidFadeBand := 4.0
## Zombies further than this from the player only make decisions every 4th
## frame (they keep walking smoothly in between). Separate from
## fltMidRadius, so the CPU saving and the look can be tuned apart.
@export var fltThinkLessRadius := 55.0
@export_group("Behaviour")
## Idle zombies start chasing inside this radius of the player.
@export var fltAggroRadius := 35.0
## Personal space between zombies. Zombies within fltCrowdSpaceRadius of the
## player (roughly the 3D range) keep the wider spacing and queue behind each
## other, so the crowd around you reads as individuals instead of a clump.
## Further out zombies only do cheap spacing, since they're sprites anyway.
@export var fltSeparationRadius := 0.8
@export var fltSeparationRadiusNear := 1.1
@export var fltCrowdSpaceRadius := 12.0
## Chasing zombies stop this far from the player instead of piling in.
@export var fltStopDistance := 1.3
## Chasing zombies within this distance turn to face the player, even when
## they are stuck in the crowd or being shoved sideways.
@export var fltFacePlayerRadius := 6.0
## Swipe loops per second for 3D zombies grabbing the player (each loop is
## a left then a right swipe). Only the 3D bodies show attacks.
@export_range(0.1, 3.0, 0.05) var fltAttackSpeed := 0.8
## Killed zombies stay dead: once the body has sunk away it leaves the horde
## instead of coming back as a fresh zombie, so the horde thins out as you
## kill. Off = the horde always keeps its size (dead ones respawn out of
## sight).
@export var bolStayDead := false
## Seconds a body lies on the ground before it sinks away. Longer leaves
## more bodies about (each still costs a little to simulate and draw).
@export_range(0.0, 600.0, 0.5) var fltCorpseTime := CORPSE_TIME
@export_group("Bosses")
## How many of the horde are bosses. Set when the horde spawns (set_count).
@export_range(0, 64, 1) var intBossCount := 3
## The boss models (zombies/boss_roster.tres; the importer fills it from
## zombies/models/bosses/). Empty: bosses use the normal models, scaled up.
@export var resBossRoster: ZombieRoster = preload("res://zombies/boss_roster.tres")
## How much bigger than a normal zombie a boss is drawn (3D body, sprites
## and blob shadow), on top of the model's own size. Also widens its
## personal space and reach.
@export_range(0.5, 4.0, 0.05) var fltBossScale := 1.6
## Random size difference between bosses: 0.08 = up to 8% either way.
@export_range(0.0, 0.5, 0.01) var fltBossScaleVariation := 0.08
@export_range(1.0, 5000.0, 10.0) var fltBossHealth := 600.0
## Walking speed in m/s (normal zombies walk 1 to 2.2, runners 3.4).
@export_range(0.2, 5.0, 0.1) var fltBossSpeed := 1.3
## Share of a hit's knockback (and the player's shove) a boss takes: 0.3
## moves it 30% as far as a normal zombie.
@export_range(0.0, 1.0, 0.05) var fltBossKnockback := 0.3
## Whether knockdown hits (charged swing, barge) floor a boss. Off: it only
## staggers. Killing blows always floor it.
@export var bolBossKnockdown := false
## Health the player gets back for killing a boss.
@export_range(0.0, 200.0, 1.0) var fltBossKillHeal := 40.0
## Bosses swipe at fltAttackSpeed times this: slower, heavier blows.
@export_range(0.1, 2.0, 0.05) var fltBossAttackSpeed := 0.6
@export_group("")

## Obstacle footprints for the flow field; nodObstacles adds to these.
var objObstacleArray: Array[Rect2] = []
var bolDebugTint := false

var intCount := 0
var vc2PosArray := PackedVector2Array()  ## XZ position
var fltHeightArray := PackedFloat32Array()  ## height, eased toward the ground grid
var vc2VelocityArray := PackedVector2Array()
var fltYawArray := PackedFloat32Array()  ## heading, 0 faces -Z
var fltTargetYawArray := PackedFloat32Array()  ## heading each zombie turns toward
var fltSpeedArray := PackedFloat32Array()
var fltPhaseArray := PackedFloat32Array()  ## walk cycle 0..1
var fltScaleArray := PackedFloat32Array()
var intStateArray := PackedByteArray()
var intTierArray := PackedByteArray()
var intVariantArray := PackedByteArray()  ## model index in the roster
var fltTintSeedArray := PackedFloat32Array()  ## picks clothing colours, see zombie_tint.gdshaderinc
var fltFadeArray := PackedFloat32Array()  ## how much of the 3D body shows, 0..1, while it has a pool slot
var fltHealthArray := PackedFloat32Array()
## 1 for a boss, 0 for a normal zombie.
var intBossArray := PackedByteArray()
## Gameplay size: 1 for normal zombies, the boss's scale for bosses. Widens
## personal space, reach and stride (fltScaleArray is only how big it's drawn).
var fltSizeArray := PackedFloat32Array()
## Knocked (STATE_STAGGER and up): seconds since the hit. Chasing: seconds
## spent within grabbing reach of the player (0 when out of reach).
var fltStateTimeArray := PackedFloat32Array()
## Chasing zombies currently grabbing the player (see GRAB_DELAY).
var intGrabbing := 0
## Zombies lying down (down or dead) as of the last sim step, plus any
## knocked down since. While it is 0 the per-zombie lying checks are skipped.
var _intLyingCount := 0
## Dead zombies to take out of the horde after this frame's simulation
## (bolStayDead), in the order found.
var _intRemoveArray := PackedInt32Array()

var objFlow: FlowField
var dicStats := {
	"near": 0, "mid": 0, "far": 0, "chasing": 0,
	"sim_ms": 0.0, "tier_ms": 0.0, "flow_ms": 0.0,
	"atlas": "baking",
	"near_entries": 0,  # zombies given a 3D body so far (for tests)
	"knocked": 0, "down": 0, "dead": 0, "grabbing": 0, "kills": 0,
	"bosses": 0, "boss_kills": 0, "boss_mid": 0, "boss_far": 0,
	"boss_atlas": "none",
}

var _objRng := RandomNumberGenerator.new()
var _intFrame := 0
var _fltTime := 0.0
var _intHashWidth := 0
var _intKeyArray := PackedInt64Array()
var _intCellStartArray := PackedInt32Array()
var _intCellEndArray := PackedInt32Array()
var _intNearKeyArray := PackedInt64Array()

var _nodNearPoolArray: Array[Zombie] = []
## Which agent each pooled 3D zombie shows (-1 = free), and the reverse.
## Assignments stick while an agent stays near, so meshes only swap when a
## new zombie enters the 3D range.
var _intSlotAgentArray := PackedInt32Array()
var _intAgentSlotArray := PackedInt32Array()
var _intNearStampArray := PackedInt32Array()
var _resMidMultiMesh: MultiMesh
var _resFarMultiMesh: MultiMesh
var _resQuad: QuadMesh
var _nodFarInstance: MultiMeshInstance3D
var _fltMidBufferArray := PackedFloat32Array()
var _fltFarBufferArray := PackedFloat32Array()
var _resBlobMultiMesh: MultiMesh
var _resBlobMaterial: ShaderMaterial
var _fltBlobBufferArray := PackedFloat32Array()
var _intMidCount := 0
var _intFarCount := 0
var _resBillboardMaterial: ShaderMaterial
var _resFarMaterial: ShaderMaterial
var _resDebugOverlay: StandardMaterial3D
var _bolAtlasReady := false
## Bosses get their own billboards and far triangles, sized to their bake.
var _resBossMidMultiMesh: MultiMesh
var _resBossFarMultiMesh: MultiMesh
var _resBossQuad: QuadMesh
var _nodBossFarInstance: MultiMeshInstance3D
var _resBossBillboardMaterial: ShaderMaterial
var _resBossFarMaterial: ShaderMaterial
var _fltBossMidBufferArray := PackedFloat32Array()
var _fltBossFarBufferArray := PackedFloat32Array()
var _intBossMidCount := 0
var _intBossFarCount := 0
## Number of bosses in the horde (so the per-zombie boss checks can be skipped).
var _intBosses := 0
var _bolBossAtlasReady := false


func _ready() -> void:
	# Physics interpolation smooths the player and camera between physics
	# ticks. The horde moves its zombies every rendered frame itself, so it
	# opts out (otherwise they would lag a tick behind and smear).
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_objRng.seed = 4242
	if nodCamera == null and nodPlayer != null:
		nodCamera = nodPlayer.get("nodCamera") as Camera3D
	objObstacleArray.append_array(box_footprints(nodObstacles))
	objFlow = FlowField.new(fltArenaHalf, 1.0)
	for objRect in objObstacleArray:
		objFlow.block_rect(objRect.grow(0.4))
	_intHashWidth = int(ceil(fltArenaHalf * 2.0 / HASH_CELL)) + 1
	_intCellStartArray.resize(_intHashWidth * _intHashWidth)
	_intCellEndArray.resize(_intHashWidth * _intHashWidth)
	_build_render()
	set_count(intInitialCount)
	objFlow.request_target(_player_xz())

	_load_sprites()
	_load_boss_sprites()
	_bake_terrain()


## Sample the level's ground heights once its collision is in the physics
## world, so zombies follow ramps, stairs and terraces.
func _bake_terrain() -> void:
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	objFlow.bake_heights(get_world_3d().direct_space_state)
	_update_blob_ground()
	for intIndex in intCount:
		fltHeightArray[intIndex] = objFlow.height_at(vc2PosArray[intIndex])


## The XZ footprints of every box collision shape under nodRoot, in world
## space, for the flow field.
static func box_footprints(nodRoot: Node) -> Array[Rect2]:
	var objRectArray: Array[Rect2] = []
	if nodRoot == null:
		return objRectArray
	for nodChild in nodRoot.find_children("*", "CollisionShape3D", true, false):
		var nodShape := nodChild as CollisionShape3D
		var resBox := nodShape.shape as BoxShape3D
		if resBox == null or nodShape.disabled:
			continue
		var trnShape := nodShape.global_transform
		var vc3Half := resBox.size * 0.5
		var objRect := Rect2()
		for intCorner in 8:
			var vc3Local := Vector3(
					vc3Half.x if intCorner & 1 else -vc3Half.x,
					vc3Half.y if intCorner & 2 else -vc3Half.y,
					vc3Half.z if intCorner & 4 else -vc3Half.z)
			var vc3World := trnShape * vc3Local
			var vc2Point := Vector2(vc3World.x, vc3World.z)
			if intCorner == 0:
				objRect = Rect2(vc2Point, Vector2.ZERO)
			else:
				objRect = objRect.expand(vc2Point)
		objRectArray.append(objRect)
	return objRectArray


## Use the saved bake (zombies/sprite_baker.tscn makes it). The game never
## bakes by itself: without a usable bake only the 3D zombies are drawn, and
## an out-of-date one is still used, with a warning.
func _load_sprites() -> void:
	var resSaved: SpriteBake = null
	if ResourceLoader.exists(SpriteBaker.BAKED_PATH):
		resSaved = load(SpriteBaker.BAKED_PATH) as SpriteBake
	var strReason := SpriteBaker.unusable_reason(resSaved)
	if strReason != "":
		push_warning("Zombie sprites not loaded: %s. Run zombies/sprite_baker.tscn (F6) and press Bake zombies." % strReason)
		_on_baked(null)
		return
	var strStale := SpriteBaker.stale_reason(resSaved, resRoster)
	if strStale != "":
		push_warning("Zombie sprites may be out of date: %s. Run zombies/sprite_baker.tscn (F6) and press Bake zombies." % strStale)
	_on_baked(resSaved)
	dicStats.atlas = "loaded" if strStale == "" else "loaded (out of date)"


## The bosses' sprites: their own bake (SpriteBaker "Bake bosses"). While
## the boss roster is empty the bosses are scaled-up normal zombies, so they
## use the normal bake. Without a usable boss bake bosses are only drawn in 3D.
func _load_boss_sprites() -> void:
	if not _has_boss_models():
		dicStats.boss_atlas = "normal zombie sprites (no boss models yet)"
		return
	var resSaved: SpriteBake = null
	if ResourceLoader.exists(SpriteBaker.BOSS_BAKED_PATH):
		resSaved = load(SpriteBaker.BOSS_BAKED_PATH) as SpriteBake
	var strReason := SpriteBaker.unusable_reason(resSaved)
	if strReason != "":
		push_warning("Boss sprites not loaded: %s. Run zombies/sprite_baker.tscn (F6) and press Bake bosses." % strReason)
		_set_boss_sprites(null)
		dicStats.boss_atlas = "unavailable (bosses only drawn in 3D)"
		return
	var strStale := SpriteBaker.stale_reason(resSaved, resBossRoster)
	if strStale != "":
		push_warning("Boss sprites may be out of date: %s. Run zombies/sprite_baker.tscn (F6) and press Bake bosses." % strStale)
	_set_boss_sprites(resSaved)
	dicStats.boss_atlas = "loaded" if strStale == "" else "loaded (out of date)"


func _has_boss_models() -> bool:
	return resBossRoster != null and resBossRoster.appearance_count() > 0


## The roster bosses are drawn from: the boss models, or the normal ones
## while there are no boss models.
func boss_roster() -> ZombieRoster:
	return resBossRoster if _has_boss_models() else resRoster


func _roster_of(intIndex: int) -> ZombieRoster:
	return boss_roster() if intBossArray[intIndex] != 0 else resRoster


func _exit_tree() -> void:
	if objFlow:
		objFlow.finish()


func _process(fltDelta: float) -> void:
	step(minf(fltDelta, 0.05))


## One simulation + render update. Public so the benchmark can drive it.
func step(fltDelta: float) -> void:
	_fltTime += fltDelta
	_intFrame += 1
	var intStartUsec := Time.get_ticks_usec()
	objFlow.request_target(_player_xz())
	_simulate(fltDelta)
	var intSimEndUsec := Time.get_ticks_usec()
	_update_tiers(fltDelta)
	var intTierEndUsec := Time.get_ticks_usec()
	dicStats.sim_ms = (intSimEndUsec - intStartUsec) / 1000.0
	dicStats.tier_ms = (intTierEndUsec - intSimEndUsec) / 1000.0
	dicStats.flow_ms = objFlow.fltLastBuildMs


func set_count(intNewCount: int) -> void:
	intNewCount = clampi(intNewCount, 0, MAX_ZOMBIES)
	var intOldCount := intCount
	vc2PosArray.resize(intNewCount)
	fltHeightArray.resize(intNewCount)
	vc2VelocityArray.resize(intNewCount)
	fltYawArray.resize(intNewCount)
	fltTargetYawArray.resize(intNewCount)
	fltSpeedArray.resize(intNewCount)
	fltPhaseArray.resize(intNewCount)
	fltScaleArray.resize(intNewCount)
	intStateArray.resize(intNewCount)
	intTierArray.resize(intNewCount)
	intVariantArray.resize(intNewCount)
	fltTintSeedArray.resize(intNewCount)
	fltFadeArray.resize(intNewCount)
	fltHealthArray.resize(intNewCount)
	intBossArray.resize(intNewCount)
	fltSizeArray.resize(intNewCount)
	fltStateTimeArray.resize(intNewCount)
	_intAgentSlotArray.resize(intNewCount)
	_intNearStampArray.resize(intNewCount)
	var vc2PlayerPos := _player_xz()
	for intIndex in range(intOldCount, intNewCount):
		var vc2Pos := Vector2.ZERO
		for intAttempt in 40:
			vc2Pos = Vector2(_objRng.randf_range(-fltArenaHalf + 2.0, fltArenaHalf - 2.0),
					_objRng.randf_range(-fltArenaHalf + 2.0, fltArenaHalf - 2.0))
			if vc2Pos.distance_to(vc2PlayerPos) > 20.0 and not objFlow.is_blocked(vc2Pos):
				break
		vc2PosArray[intIndex] = vc2Pos
		fltHeightArray[intIndex] = objFlow.height_at(vc2Pos)
		vc2VelocityArray[intIndex] = Vector2.ZERO
		fltYawArray[intIndex] = _objRng.randf() * TAU
		fltTargetYawArray[intIndex] = fltYawArray[intIndex]
		# a few runners keep things tense
		fltSpeedArray[intIndex] = 3.4 if _objRng.randf() < 0.05 else _objRng.randf_range(1.0, 2.2)
		fltPhaseArray[intIndex] = _objRng.randf()
		fltScaleArray[intIndex] = _objRng.randf_range(0.9, 1.08)
		intStateArray[intIndex] = STATE_IDLE
		intTierArray[intIndex] = TIER_FAR
		intVariantArray[intIndex] = resRoster.pick(_objRng) if resRoster else 0
		fltTintSeedArray[intIndex] = _objRng.randf()
		fltFadeArray[intIndex] = 0.0
		fltHealthArray[intIndex] = ZOMBIE_HEALTH
		fltStateTimeArray[intIndex] = 0.0
		intBossArray[intIndex] = 0
		fltSizeArray[intIndex] = 1.0
		if intIndex < mini(intBossCount, MAX_BOSSES):
			_make_boss(intIndex)
		var intBlob := intIndex * BLOB_STRIDE
		_fltBlobBufferArray[intBlob] = BLOB_SIZE * fltScaleArray[intIndex]
		_fltBlobBufferArray[intBlob + 5] = 1.0
		_fltBlobBufferArray[intBlob + 10] = BLOB_SIZE * fltScaleArray[intIndex]
		_intAgentSlotArray[intIndex] = -1
		_intNearStampArray[intIndex] = -1
	intCount = intNewCount
	_intKeyArray.resize(intNewCount)
	_intBosses = 0
	for intIndex in intCount:
		_intBosses += intBossArray[intIndex]
	dicStats.bosses = _intBosses


## Turn zombie intIndex into a boss: bigger, slower, tougher, a boss model.
func _make_boss(intIndex: int) -> void:
	intBossArray[intIndex] = 1
	var fltScale := fltBossScale * (1.0 + _objRng.randf_range(-fltBossScaleVariation, fltBossScaleVariation))
	fltScaleArray[intIndex] = fltScale
	fltSizeArray[intIndex] = fltScale
	fltSpeedArray[intIndex] = fltBossSpeed * _objRng.randf_range(0.9, 1.1)
	fltHealthArray[intIndex] = fltBossHealth
	var resBossModels := boss_roster()
	intVariantArray[intIndex] = resBossModels.pick(_objRng) if resBossModels else 0


func set_debug_tint(bolOn: bool) -> void:
	bolDebugTint = bolOn
	for resMaterial: ShaderMaterial in [_resBillboardMaterial, _resFarMaterial, _resBossBillboardMaterial, _resBossFarMaterial]:
		resMaterial.set_shader_parameter("debug_tint", bolOn)
	for nodZombie in _nodNearPoolArray:
		nodZombie.set_debug_overlay(_resDebugOverlay if bolOn else null)


## For tests: (median, 5th percentile) distance from each zombie within
## fltCrowdSpaceRadius of the player to its nearest neighbour.
func nearest_gap_stats() -> Vector2:
	var vc2PlayerPos := _player_xz()
	var fltGapArray := PackedFloat32Array()
	var fltLimitSq := fltCrowdSpaceRadius * fltCrowdSpaceRadius
	for intIndex in intCount:
		if vc2PosArray[intIndex].distance_squared_to(vc2PlayerPos) > fltLimitSq:
			continue
		var fltBestSq := INF
		for intOther in intCount:
			if intOther != intIndex:
				fltBestSq = minf(fltBestSq, vc2PosArray[intIndex].distance_squared_to(vc2PosArray[intOther]))
		fltGapArray.append(sqrt(fltBestSq))
	if fltGapArray.is_empty():
		return Vector2.ZERO
	fltGapArray.sort()
	var intGapCount := fltGapArray.size()
	return Vector2(fltGapArray[floori(intGapCount * 0.5)], fltGapArray[floori(intGapCount * 0.05)])


func _player_xz() -> Vector2:
	if nodPlayer == null:
		return Vector2.ZERO
	var vc3PlayerPos := nodPlayer.global_position
	return Vector2(vc3PlayerPos.x, vc3PlayerPos.z)


# --- simulation -------------------------------------------------------------

func _simulate(fltDelta: float) -> void:
	var intZombieCount := intCount
	if intZombieCount == 0:
		return
	var fltHalf := fltArenaHalf
	var fltInvCell := 1.0 / HASH_CELL
	var intHashWidth := _intHashWidth

	# Spatial hash: sort (cell << INDEX_BITS | index) keys natively, then
	# record where each cell's run starts and ends in the sorted keys.
	for intIndex in intZombieCount:
		var vc2Pos := vc2PosArray[intIndex]
		var intCellX := clampi(int((vc2Pos.x + fltHalf) * fltInvCell), 0, intHashWidth - 1)
		var intCellY := clampi(int((vc2Pos.y + fltHalf) * fltInvCell), 0, intHashWidth - 1)
		_intKeyArray[intIndex] = ((intCellY * intHashWidth + intCellX) << INDEX_BITS) | intIndex
	_intKeyArray.sort()
	_intCellStartArray.fill(0)
	_intCellEndArray.fill(0)
	var intPrevCell := -1
	for intKey in intZombieCount:
		var intCell := _intKeyArray[intKey] >> INDEX_BITS
		if intCell != intPrevCell:
			_intCellStartArray[intCell] = intKey
			if intPrevCell != -1:
				_intCellEndArray[intPrevCell] = intKey
			intPrevCell = intCell
	if intPrevCell != -1:
		_intCellEndArray[intPrevCell] = intZombieCount

	var vc2PlayerPos := _player_xz()
	var fltSpaceSq := fltCrowdSpaceRadius * fltCrowdSpaceRadius
	var fltStopSq := fltStopDistance * fltStopDistance
	var fltAggroSq := fltAggroRadius * fltAggroRadius
	var fltLose := fltAggroRadius * 1.6
	var fltLoseSq := fltLose * fltLose
	var fltThinkLessSq := fltThinkLessRadius * fltThinkLessRadius
	var fltFaceSq := fltFacePlayerRadius * fltFacePlayerRadius
	# flow field grid, for the coasting zombies below
	var vc2FlowOrigin := objFlow.vc2Origin
	var fltFlowInvCell := 1.0 / objFlow.fltCellSize
	var intFlowWidth := objFlow.intWidth
	var intFlowBlockedArray := objFlow.intBlockedArray
	var fltFlowHeightArray := objFlow.fltHeightArray
	var fltFlowMaxStep := objFlow.fltMaxStep
	var intSlice4 := _intFrame & 3
	var intSlice2 := _intFrame & 1
	var intContact := 0
	var intChasing := 0
	var intKnocked := 0
	var intLying := 0
	var bolAnyLying := _intLyingCount > 0
	var intGrabbers := 0
	var fltGrabDist := fltStopDistance + GRAB_MARGIN
	var fltGrabSq := fltGrabDist * fltGrabDist
	var bolBosses := _intBosses > 0

	for intIndex in intZombieCount:
		var intState := intStateArray[intIndex]
		if intState >= STATE_STAGGER:
			_simulate_knocked(intIndex, fltDelta)
			intKnocked += 1
			if intState >= STATE_DOWN:
				intLying += 1
			continue
		var vc2Pos := vc2PosArray[intIndex]
		var vc2ToPlayer := vc2PlayerPos - vc2Pos
		var fltDistSq := vc2ToPlayer.length_squared()
		# Bosses are bigger: they stop, reach and grab from further away.
		var bolBoss := bolBosses and intBossArray[intIndex] != 0
		var fltMyStop := fltStopDistance
		var fltMyStopSq := fltStopSq
		var fltMyGrabSq := fltGrabSq
		if bolBoss:
			var fltReach := boss_reach(intIndex)
			fltMyStop += fltReach
			fltMyStopSq = fltMyStop * fltMyStop
			fltMyGrabSq = (fltGrabDist + fltReach) * (fltGrabDist + fltReach)
		if intState == STATE_IDLE and fltDistSq < fltAggroSq:
			intState = STATE_CHASE
			intStateArray[intIndex] = intState
		elif intState == STATE_CHASE and fltDistSq > fltLoseSq:
			intState = STATE_IDLE
			intStateArray[intIndex] = intState
		if intState == STATE_CHASE:
			intChasing += 1
			# within reach: reaching for the player, then grabbing
			if fltDistSq < fltMyGrabSq:
				fltStateTimeArray[intIndex] += fltDelta
				if fltStateTimeArray[intIndex] > GRAB_DELAY:
					intGrabbers += 1
			else:
				fltStateTimeArray[intIndex] = 0.0

		# Behaviour is tiered by distance from the player, like rendering:
		#   close (< fltCrowdSpaceRadius): every frame, full spacing and queueing
		#   mid   (< fltThinkLessRadius): every other frame, cheap spacing (own cell,
		#         3 neighbours), head for the player
		#   far:  a quarter per frame, no spacing, head for the player
		# Only the decisions are staggered: on the frames in between, a zombie
		# keeps walking with the velocity it last chose (coasting), so every
		# zombie still moves every frame and nothing steps or judders.
		# fltStep is how long the decision lasts, for the velocity smoothing.
		var bolClose := fltDistSq < fltSpaceSq
		var fltStep := fltDelta
		var intMaxNeighbours := MAX_NEIGHBOURS
		var bolThink := true
		if fltDistSq > fltThinkLessSq:
			bolThink = (intIndex & 3) == intSlice4
			fltStep = fltDelta * 4.0
			intMaxNeighbours = 0
		elif not bolClose:
			bolThink = (intIndex & 1) == intSlice2
			fltStep = fltDelta * 2.0
			intMaxNeighbours = 3
		elif vc2VelocityArray[intIndex].length_squared() < 0.04:
			# close but standing in the queue: every other frame is plenty
			bolThink = (intIndex & 1) == intSlice2
			fltStep = fltDelta * 2.0
		if not bolThink:
			# Coast: keep walking with the last velocity. Written out here
			# rather than calling FlowField, since it runs for most of the
			# horde every frame.
			var vc2CoastVel := vc2VelocityArray[intIndex]
			var fltCoastSpeed := vc2CoastVel.length()
			if fltCoastSpeed > 0.01:
				var vc2CoastPos := vc2Pos + vc2CoastVel * fltDelta
				var intFromCell := clampi(int((vc2Pos.y - vc2FlowOrigin.y) * fltFlowInvCell), 0, intFlowWidth - 1) * intFlowWidth \
						+ clampi(int((vc2Pos.x - vc2FlowOrigin.x) * fltFlowInvCell), 0, intFlowWidth - 1)
				var intToCell := clampi(int((vc2CoastPos.y - vc2FlowOrigin.y) * fltFlowInvCell), 0, intFlowWidth - 1) * intFlowWidth \
						+ clampi(int((vc2CoastPos.x - vc2FlowOrigin.x) * fltFlowInvCell), 0, intFlowWidth - 1)
				if intToCell == intFromCell or (intFlowBlockedArray[intToCell] == 0 \
						and absf(fltFlowHeightArray[intToCell] - fltFlowHeightArray[intFromCell]) <= fltFlowMaxStep):
					vc2PosArray[intIndex] = vc2CoastPos
					fltHeightArray[intIndex] = lerpf(fltHeightArray[intIndex], fltFlowHeightArray[intToCell], minf(1.0, fltDelta * 10.0))
				fltPhaseArray[intIndex] = fposmod(fltPhaseArray[intIndex] + fltCoastSpeed * fltDelta * 0.6 / fltSizeArray[intIndex], 1.0)
			fltYawArray[intIndex] = lerp_angle(fltYawArray[intIndex], fltTargetYawArray[intIndex], minf(1.0, fltDelta * 6.0))
			continue

		# Where this zombie wants to go. Heading for the player uses the
		# flow field: it's one lookup in a map that's already built, as cheap
		# as a straight line, and it stops zombies jamming against walls.
		var vc2Desired := Vector2.ZERO
		if intState == STATE_CHASE:
			if fltDistSq < fltMyStopSq:
				vc2Desired = Vector2.ZERO  # in arm's reach: stop (attacks come in step 2)
			elif fltDistSq < (fltMyStop + 1.7) * (fltMyStop + 1.7):
				# Arrive: slow down over the last metre instead of walking
				# full speed into the stop distance and bouncing off it.
				var fltDist := sqrt(fltDistSq)
				vc2Desired = vc2ToPlayer / fltDist * clampf(fltDist - fltMyStop, 0.0, 1.0)
			else:
				vc2Desired = objFlow.sample(vc2Pos)
		elif intIndex % 3 != 0:
			# Idle: mill about slowly wherever they are (on any level) until
			# the player comes within fltAggroRadius. Every third one just stands.
			var fltAngle := float(intIndex) * 2.39996 + sin(_fltTime * 0.13 + float(intIndex)) * 2.5
			vc2Desired = Vector2(cos(fltAngle), sin(fltAngle)) * 0.25 / fltSpeedArray[intIndex]

		# Separation. Close zombies check the 2x2 hash cells around them and
		# also look for someone directly ahead; mid zombies check their own
		# cell only.
		var fltRadius := fltSeparationRadiusNear if bolClose else fltSeparationRadius
		var fltRadiusSq := fltRadius * fltRadius
		var fltAheadSq := fltRadiusSq * 2.25  # 1.5 r
		if bolBoss:
			intMaxNeighbours *= 2  # a big body has more zombies around it
		var vc2Push := Vector2.ZERO
		var intFound := 0
		var bolBlocked := false
		# Speed (along our way) of the slowest zombie right in front: we
		# follow it at that speed instead of stopping dead.
		var fltLeaderSpeed := INF
		if intMaxNeighbours > 0:
			var fltCellX := (vc2Pos.x + fltHalf) * fltInvCell
			var fltCellY := (vc2Pos.y + fltHalf) * fltInvCell
			var intCellX0 := clampi(int(fltCellX - 0.5), 0, intHashWidth - 2) if bolClose else clampi(int(fltCellX), 0, intHashWidth - 1)
			var intCellY0 := clampi(int(fltCellY - 0.5), 0, intHashWidth - 2) if bolClose else clampi(int(fltCellY), 0, intHashWidth - 1)
			var intSpan := 2 if bolClose else 1
			if bolBoss and bolClose:
				# a boss's personal space is wider than half a cell: look one
				# cell further each way
				intCellX0 = clampi(int(fltCellX) - 1, 0, intHashWidth - 3)
				intCellY0 = clampi(int(fltCellY) - 1, 0, intHashWidth - 3)
				intSpan = 3
			for intOffsetY in intSpan:
				var intRow := (intCellY0 + intOffsetY) * intHashWidth + intCellX0
				for intOffsetX in intSpan:
					var intKey := _intCellStartArray[intRow + intOffsetX]
					var intKeyEnd := _intCellEndArray[intRow + intOffsetX]
					while intKey < intKeyEnd and intFound < intMaxNeighbours:
						var intOther := _intKeyArray[intKey] & INDEX_MASK
						intKey += 1
						if intOther == intIndex or (bolAnyLying and intStateArray[intOther] >= STATE_DOWN):
							continue  # ourselves, or lying on the ground: walk over it
						if absf(fltHeightArray[intOther] - fltHeightArray[intIndex]) > 1.0:
							continue  # on another level (above or below a ledge)
						var vc2Diff := vc2Pos - vc2PosArray[intOther]
						var fltDiffSq := vc2Diff.length_squared()
						var fltPairRadius := fltRadius
						var fltPairRadiusSq := fltRadiusSq
						var fltPairAheadSq := fltAheadSq
						if bolBosses and (bolBoss or intBossArray[intOther] != 0):
							# a boss needs more room: space by both bodies' sizes
							fltPairRadius = fltRadius * 0.5 * (fltSizeArray[intIndex] + fltSizeArray[intOther])
							fltPairRadiusSq = fltPairRadius * fltPairRadius
							fltPairAheadSq = fltPairRadiusSq * 2.25
						if fltDiffSq < fltPairRadiusSq and fltDiffSq > 0.000001:
							var fltDist := sqrt(fltDiffSq)
							vc2Push += vc2Diff * ((fltPairRadius - fltDist) / fltDist)
							intFound += 1
						# Someone close in front of us (vc2Diff points from them to
						# us): within 1.5 r and roughly straight ahead, or touching
						# us anywhere on our forward side.
						var fltAhead := -vc2Diff.dot(vc2Desired)
						if bolClose and fltDiffSq < fltPairAheadSq and (fltAhead > 0.7 * sqrt(fltDiffSq) or (fltAhead > 0.0 and fltDiffSq < fltPairRadiusSq)):
							bolBlocked = true
							fltLeaderSpeed = minf(fltLeaderSpeed, maxf(0.0, vc2VelocityArray[intOther].dot(vc2Desired)))
		# Queue instead of shoving. A chasing zombie doesn't step into a
		# hash cell that is already full, and a close zombie also waits when
		# someone is right in front of it. Without this the back rows push
		# the front rows together and the crowd packs into a blob.
		if intState == STATE_CHASE and fltDistSq > fltMyStopSq + 1.0:
			var intCellCap := CELL_CAP_CLOSE if bolClose else CELL_CAP_MID
			var vc2Look := vc2Pos + vc2Desired * HASH_CELL * 0.75
			var intLookX := clampi(int((vc2Look.x + fltHalf) * fltInvCell), 0, intHashWidth - 1)
			var intLookY := clampi(int((vc2Look.y + fltHalf) * fltInvCell), 0, intHashWidth - 1)
			var intLookCell := intLookY * intHashWidth + intLookX
			var intOwnCell := clampi(int((vc2Pos.y + fltHalf) * fltInvCell), 0, intHashWidth - 1) * intHashWidth + clampi(int((vc2Pos.x + fltHalf) * fltInvCell), 0, intHashWidth - 1)
			# Only refuse to step into a cell that is full and more crowded
			# than our own. Inside an evenly packed crowd every cell is over
			# the cap, and refusing all of them froze the whole crowd; there
			# the follow-the-leader rule below keeps the spacing instead.
			var intLookFill := _intCellEndArray[intLookCell] - _intCellStartArray[intLookCell]
			var intOwnFill := _intCellEndArray[intOwnCell] - _intCellStartArray[intOwnCell]
			var bolAheadFull := intLookCell != intOwnCell and intLookFill >= intCellCap and intLookFill >= intOwnFill
			if bolAheadFull:
				vc2Desired = Vector2.ZERO
			elif bolBlocked:
				# Follow the one in front: walk on at its speed, so a queue
				# moves as a whole instead of waiting for gaps to open.
				# Their velocity is per second and ours is still a unit
				# direction here, hence the division.
				vc2Desired *= minf(1.0, fltLeaderSpeed / fltSpeedArray[intIndex])
		vc2Desired *= fltSpeedArray[intIndex]

		# Don't keep walking into the zombie in front: drop the part of the
		# walk that points against the separation push. This is what stops a
		# chasing crowd from compressing into one blob.
		var fltPushSq := vc2Push.length_squared()
		if fltPushSq > 0.0001:
			var vc2PushDir := vc2Push / sqrt(fltPushSq)
			var fltInto := vc2Desired.dot(vc2PushDir)
			if fltInto < 0.0:
				vc2Desired -= vc2PushDir * fltInto

		# Separation is a velocity, not a jump in position: overlapping
		# zombies ease apart at a capped speed, and a small overlap (a
		# packed crowd that has settled) is left alone. Jumping out of every
		# overlap each frame is what made a crowd around a standing player
		# twitch back and forth.
		var fltPushLen := sqrt(fltPushSq)
		if fltPushLen > SEPARATION_SLACK:
			vc2Desired += vc2Push * (minf((fltPushLen - SEPARATION_SLACK) * SEPARATION_RATE, SEPARATION_MAX_SPEED) / fltPushLen)

		# The player plows through: zombies in contact get shoved aside,
		# also as a (faster) velocity.
		var fltContact := 0.9 + (boss_reach(intIndex) if bolBoss else 0.0)
		if fltDistSq < fltContact * fltContact:
			intContact += 1
			var fltDist := sqrt(maxf(fltDistSq, 0.0001))
			var fltShove := minf((fltContact - fltDist) * SHOVE_RATE, SHOVE_MAX_SPEED)
			if bolBoss:
				fltShove *= fltBossKnockback  # bosses barely budge
			vc2Desired -= vc2ToPlayer / fltDist * fltShove

		var vc2Vel := vc2VelocityArray[intIndex].lerp(vc2Desired, minf(1.0, fltStep * VELOCITY_RESPONSE))
		if vc2Desired == Vector2.ZERO and vc2Vel.length_squared() < 0.0025:
			vc2Vel = Vector2.ZERO  # settled: stand still rather than creep

		var vc2NewPos := vc2Pos + vc2Vel * fltDelta
		if objFlow.move_blocked(vc2Pos, vc2NewPos):
			var vc2SlideX := Vector2(vc2NewPos.x, vc2Pos.y)
			var vc2SlideY := Vector2(vc2Pos.x, vc2NewPos.y)
			if not objFlow.move_blocked(vc2Pos, vc2SlideX):
				vc2NewPos = vc2SlideX
			elif not objFlow.move_blocked(vc2Pos, vc2SlideY):
				vc2NewPos = vc2SlideY
			else:
				vc2NewPos = vc2Pos
		vc2NewPos.x = clampf(vc2NewPos.x, -fltHalf + 0.5, fltHalf - 0.5)
		vc2NewPos.y = clampf(vc2NewPos.y, -fltHalf + 0.5, fltHalf - 0.5)
		vc2VelocityArray[intIndex] = vc2Vel
		var fltSpeed := vc2Vel.length()
		# Facing: chasing zombies near the player face them, even when stuck
		# or shoved sideways; others face where they walk. Small shoves
		# don't turn anyone.
		if intState == STATE_CHASE and fltDistSq < fltFaceSq:
			fltTargetYawArray[intIndex] = atan2(-vc2ToPlayer.x, -vc2ToPlayer.y)
		elif fltSpeed > 0.3:
			fltTargetYawArray[intIndex] = atan2(-vc2Vel.x, -vc2Vel.y)
		_move_to(intIndex, vc2NewPos, fltSpeed, fltDelta)

	if not _intRemoveArray.is_empty():
		_remove_dead()
	dicStats.chasing = intChasing
	dicStats.knocked = intKnocked
	_intLyingCount = intLying
	intGrabbing = intGrabbers
	dicStats.grabbing = intGrabbers
	if nodPlayer:
		nodPlayer.set("fltCrowdDrag", minf(1.0, intContact / 6.0))
		nodPlayer.set("intGrabbers", intGrabbers)


## A zombie reeling from a hit, lying on the ground, or dead: it slides on
## with the hit's momentum (bumping others out of the way), then gets up,
## or for corpses sinks away and respawns.
func _simulate_knocked(intIndex: int, fltDelta: float) -> void:
	var intState := intStateArray[intIndex]
	var fltTime := fltStateTimeArray[intIndex] + fltDelta
	fltStateTimeArray[intIndex] = fltTime
	if intState == STATE_STAGGER and fltTime >= STAGGER_TIME:
		intStateArray[intIndex] = STATE_CHASE
		fltStateTimeArray[intIndex] = 0.0
		return
	if intState == STATE_DOWN and fltTime >= down_time(intIndex):
		intStateArray[intIndex] = STATE_CHASE
		fltStateTimeArray[intIndex] = 0.0
		return
	if intState == STATE_DEAD and fltTime >= fltCorpseTime + SINK_TIME:
		if bolStayDead:
			_intRemoveArray.append(intIndex)  # taken out after this loop over the horde
		else:
			_respawn(intIndex)
		return

	var vc2Pos := vc2PosArray[intIndex]
	var vc2Vel := vc2VelocityArray[intIndex]
	var fltSpeed := vc2Vel.length()
	if fltSpeed > 0.0:
		var fltFriction := KNOCK_FRICTION if intState == STATE_STAGGER else KNOCK_FRICTION_DOWN
		var fltNewSpeed := maxf(fltSpeed - fltFriction * fltDelta, 0.0)
		vc2Vel *= fltNewSpeed / fltSpeed
		fltSpeed = fltNewSpeed

	# Plough: pass momentum on to the standing zombies we run into.
	if fltSpeed > KNOCK_TRANSFER_MIN:
		var fltHalf := fltArenaHalf
		var fltInvCell := 1.0 / HASH_CELL
		var intCellX0 := clampi(int((vc2Pos.x + fltHalf) * fltInvCell - 0.5), 0, _intHashWidth - 2)
		var intCellY0 := clampi(int((vc2Pos.y + fltHalf) * fltInvCell - 0.5), 0, _intHashWidth - 2)
		var fltRadius := fltSeparationRadiusNear
		var vc2Dir := vc2Vel / fltSpeed
		for intOffsetY in 2:
			var intRow := (intCellY0 + intOffsetY) * _intHashWidth + intCellX0
			for intOffsetX in 2:
				for intKey in range(_intCellStartArray[intRow + intOffsetX], _intCellEndArray[intRow + intOffsetX]):
					var intOther := _intKeyArray[intKey] & INDEX_MASK
					if intOther == intIndex or intOther >= intCount or intStateArray[intOther] >= STATE_DOWN:
						continue
					var vc2Diff := vc2PosArray[intOther] - vc2Pos
					var fltDiffSq := vc2Diff.length_squared()
					if fltDiffSq > fltRadius * fltRadius or fltDiffSq < 0.000001:
						continue
					var vc2DiffDir := vc2Diff / sqrt(fltDiffSq)
					var fltClosing := vc2Vel.dot(vc2DiffDir) - vc2VelocityArray[intOther].dot(vc2DiffDir)
					if fltClosing <= 0.0:
						continue  # moving apart already
					var fltPass := fltClosing * KNOCK_TRANSFER
					var bolOtherBoss := intBossArray[intOther] != 0
					# shove mostly along the line between us, partly along our way
					var vc2Bump := (vc2DiffDir * 0.7 + vc2Dir * 0.3).normalized() * fltPass
					vc2VelocityArray[intOther] += vc2Bump * (fltBossKnockback if bolOtherBoss else 1.0)
					vc2Vel -= vc2DiffDir * fltPass
					if not bolOtherBoss and fltPass > KNOCK_STAGGER_MIN * KNOCK_TRANSFER and intStateArray[intOther] < STATE_STAGGER:
						intStateArray[intOther] = STATE_STAGGER
						fltStateTimeArray[intOther] = STAGGER_TIME * 0.4  # a shorter stumble
		fltSpeed = vc2Vel.length()

	var vc2NewPos := vc2Pos + vc2Vel * fltDelta
	if objFlow.move_blocked(vc2Pos, vc2NewPos):
		# hit a wall: stop dead along that axis
		if not objFlow.move_blocked(vc2Pos, Vector2(vc2NewPos.x, vc2Pos.y)):
			vc2NewPos.y = vc2Pos.y
			vc2Vel.y = 0.0
		elif not objFlow.move_blocked(vc2Pos, Vector2(vc2Pos.x, vc2NewPos.y)):
			vc2NewPos.x = vc2Pos.x
			vc2Vel.x = 0.0
		else:
			vc2NewPos = vc2Pos
			vc2Vel = Vector2.ZERO
	vc2NewPos.x = clampf(vc2NewPos.x, -fltArenaHalf + 0.5, fltArenaHalf - 0.5)
	vc2NewPos.y = clampf(vc2NewPos.y, -fltArenaHalf + 0.5, fltArenaHalf - 0.5)
	vc2VelocityArray[intIndex] = vc2Vel
	vc2PosArray[intIndex] = vc2NewPos
	var fltGround := objFlow.height_at(vc2NewPos)
	if intState == STATE_DEAD and fltTime > fltCorpseTime:
		fltGround -= (fltTime - fltCorpseTime) / SINK_TIME * 0.6
	fltHeightArray[intIndex] = lerpf(fltHeightArray[intIndex], fltGround, minf(1.0, fltDelta * 10.0))


## How much further than a normal zombie's zombie intIndex's body reaches,
## in metres (0 for normal zombies).
func boss_reach(intIndex: int) -> float:
	return maxf(fltSizeArray[intIndex] - 1.0, 0.0) * BOSS_REACH_PER_SIZE


## How long zombie intIndex stays down after a knockdown, getting up included.
func down_time(intIndex: int) -> float:
	return DOWN_TIME + float(intIndex % 5) * 0.25 * DOWN_VARIATION


## 0 standing .. 1 lying flat, for a zombie in any state.
func fall_amount(intIndex: int) -> float:
	var intState := intStateArray[intIndex]
	if intState < STATE_DOWN:
		return 0.0
	var fltTime := fltStateTimeArray[intIndex]
	if fltTime < FALL_TIME:
		var fltT := fltTime / FALL_TIME
		return fltT * fltT  # speeding up as it drops, like falling
	if intState == STATE_DOWN:
		var fltUntilUp := down_time(intIndex) - fltTime
		if fltUntilUp < GETUP_TIME:
			return smoothstep(0.0, 1.0, fltUntilUp / GETUP_TIME)
	return 1.0


## Bring a dead zombie back as a fresh one, out of the player's sight.
func _respawn(intIndex: int) -> void:
	var vc2PlayerPos := _player_xz()
	var vc2Pos := vc2PosArray[intIndex]
	for intAttempt in 40:
		vc2Pos = Vector2(_objRng.randf_range(-fltArenaHalf + 2.0, fltArenaHalf - 2.0),
				_objRng.randf_range(-fltArenaHalf + 2.0, fltArenaHalf - 2.0))
		if vc2Pos.distance_to(vc2PlayerPos) > RESPAWN_MIN_DISTANCE and not objFlow.is_blocked(vc2Pos):
			break
	vc2PosArray[intIndex] = vc2Pos
	fltHeightArray[intIndex] = objFlow.height_at(vc2Pos)
	vc2VelocityArray[intIndex] = Vector2.ZERO
	fltHealthArray[intIndex] = fltBossHealth if intBossArray[intIndex] != 0 else ZOMBIE_HEALTH
	fltStateTimeArray[intIndex] = 0.0
	intStateArray[intIndex] = STATE_IDLE
	_fresh_look(intIndex)


## Take the zombies listed in _intRemoveArray out of the horde for good. Each
## one's place is filled by the last zombie in the arrays, then the arrays
## shrink by one. Highest index first, so a zombie still waiting to be
## removed is never the one moved.
func _remove_dead() -> void:
	_intRemoveArray.sort()
	for intAt in range(_intRemoveArray.size() - 1, -1, -1):
		var intIndex := _intRemoveArray[intAt]
		if intIndex >= intCount:
			continue
		# its 3D body, if it has one, goes back to the pool
		var intSlot := _intAgentSlotArray[intIndex]
		if intSlot != -1:
			_intSlotAgentArray[intSlot] = -1
			_nodNearPoolArray[intSlot].visible = false
		var intLast := intCount - 1
		if intIndex != intLast:
			vc2PosArray[intIndex] = vc2PosArray[intLast]
			fltHeightArray[intIndex] = fltHeightArray[intLast]
			vc2VelocityArray[intIndex] = vc2VelocityArray[intLast]
			fltYawArray[intIndex] = fltYawArray[intLast]
			fltTargetYawArray[intIndex] = fltTargetYawArray[intLast]
			fltSpeedArray[intIndex] = fltSpeedArray[intLast]
			fltPhaseArray[intIndex] = fltPhaseArray[intLast]
			fltScaleArray[intIndex] = fltScaleArray[intLast]
			intStateArray[intIndex] = intStateArray[intLast]
			intTierArray[intIndex] = intTierArray[intLast]
			intVariantArray[intIndex] = intVariantArray[intLast]
			fltTintSeedArray[intIndex] = fltTintSeedArray[intLast]
			fltFadeArray[intIndex] = fltFadeArray[intLast]
			fltHealthArray[intIndex] = fltHealthArray[intLast]
			fltStateTimeArray[intIndex] = fltStateTimeArray[intLast]
			intBossArray[intIndex] = intBossArray[intLast]
			fltSizeArray[intIndex] = fltSizeArray[intLast]
			_intNearStampArray[intIndex] = _intNearStampArray[intLast]
			var intLastSlot := _intAgentSlotArray[intLast]
			_intAgentSlotArray[intIndex] = intLastSlot
			if intLastSlot != -1:
				_intSlotAgentArray[intLastSlot] = intIndex
			for intFloat in BLOB_STRIDE:
				_fltBlobBufferArray[intIndex * BLOB_STRIDE + intFloat] = _fltBlobBufferArray[intLast * BLOB_STRIDE + intFloat]
		_intAgentSlotArray[intLast] = -1
		set_count(intLast)
	_intRemoveArray.resize(0)


## A respawned zombie is a "new" one: give it fresh clothes.
func _fresh_look(intIndex: int) -> void:
	fltTintSeedArray[intIndex] = _objRng.randf()


## Melee hit. Every standing zombie within fltRange metres of vc3Origin and
## within fltHalfAngle radians of vc2Forward (XZ) is hit, nearest first, up
## to dicHit.max_targets of them. Works on the simulation data, so it hits
## zombies in any render tier. Bosses are hit from further away (their
## bigger body, boss_reach), take fltBossKnockback of the knock, only
## stagger unless bolBossKnockdown, and heal the player fltBossKillHeal when
## they die (boss_killed). dicHit:
##   damage       health taken (zombies have ZOMBIE_HEALTH)
##   knockback    m/s the hit sends them flying at
##   sideways     -1..1: how much the knock goes to the side (+1 = toward
##                the attacker's left), for the direction of a swing
##   knockdown    true: survivors are knocked down, false: they stagger
##   max_targets  how many zombies one hit can connect with
## Returns how many zombies were hit.
func hit_arc(vc3Origin: Vector3, vc2Forward: Vector2, fltRange: float, fltHalfAngle: float, dicHit: Dictionary) -> int:
	if intCount == 0:
		return 0
	var vc2Origin := Vector2(vc3Origin.x, vc3Origin.z)
	var vc2Fwd := vc2Forward.normalized()
	# the attacker's left, in XZ: forward (x, z) turned a quarter to the left
	var vc2Left := Vector2(vc2Fwd.y, -vc2Fwd.x)
	var fltCosLimit := cos(fltHalfAngle)
	var fltRangeSq := fltRange * fltRange
	var fltInvCell := 1.0 / HASH_CELL
	var intCellX0 := clampi(int((vc2Origin.x - fltRange + fltArenaHalf) * fltInvCell) - 1, 0, _intHashWidth - 1)
	var intCellX1 := clampi(int((vc2Origin.x + fltRange + fltArenaHalf) * fltInvCell) + 1, 0, _intHashWidth - 1)
	var intCellY0 := clampi(int((vc2Origin.y - fltRange + fltArenaHalf) * fltInvCell) - 1, 0, _intHashWidth - 1)
	var intCellY1 := clampi(int((vc2Origin.y + fltRange + fltArenaHalf) * fltInvCell) + 1, 0, _intHashWidth - 1)
	var intCandidateArray := PackedInt64Array()
	for intCellY in range(intCellY0, intCellY1 + 1):
		for intCellX in range(intCellX0, intCellX1 + 1):
			var intCell := intCellY * _intHashWidth + intCellX
			for intKey in range(_intCellStartArray[intCell], _intCellEndArray[intCell]):
				var intIndex := _intKeyArray[intKey] & INDEX_MASK
				if intIndex >= intCount or intStateArray[intIndex] >= STATE_DOWN:
					continue
				if absf(fltHeightArray[intIndex] - vc3Origin.y) > 1.2:
					continue
				var vc2Diff := vc2PosArray[intIndex] - vc2Origin
				var fltDistSq := vc2Diff.length_squared()
				var fltReach := boss_reach(intIndex) if _intBosses > 0 else 0.0
				if fltReach > 0.0:
					# a boss's body starts fltReach closer than its centre
					var fltBodyDist := maxf(sqrt(fltDistSq) - fltReach, 0.0)
					if fltBodyDist * fltBodyDist > fltRangeSq:
						continue
					if fltBodyDist > 0.3 and vc2Diff.dot(vc2Fwd) < fltCosLimit * sqrt(fltDistSq):
						continue
					fltDistSq = fltBodyDist * fltBodyDist
				else:
					if fltDistSq > fltRangeSq:
						continue
					# right on top of us always counts; otherwise it must be in the arc
					if fltDistSq > 0.09 and vc2Diff.dot(vc2Fwd) < fltCosLimit * sqrt(fltDistSq):
						continue
				intCandidateArray.append((int(fltDistSq * 1000.0) << INDEX_BITS) | intIndex)
	intCandidateArray.sort()
	var intHits := mini(intCandidateArray.size(), int(dicHit.get("max_targets", 4)))
	var fltDamage: float = dicHit.get("damage", 30.0)
	var fltKnock: float = dicHit.get("knockback", 3.0)
	var fltSideways: float = dicHit.get("sideways", 0.0)
	var bolKnockdown: bool = dicHit.get("knockdown", false)
	for intHit in intHits:
		var intIndex := intCandidateArray[intHit] & INDEX_MASK
		var vc2Diff := vc2PosArray[intIndex] - vc2Origin
		var fltDist := vc2Diff.length()
		var vc2Away := vc2Diff / fltDist if fltDist > 0.01 else vc2Fwd
		var vc2Dir := (vc2Away + vc2Left * fltSideways).normalized()
		var bolBoss := intBossArray[intIndex] != 0
		# the far end of the reach hits a bit softer
		var fltReachDist := maxf(fltDist - boss_reach(intIndex), 0.0) if bolBoss else fltDist
		var fltPower := lerpf(1.0, 0.7, clampf(fltReachDist / fltRange, 0.0, 1.0))
		vc2VelocityArray[intIndex] = vc2Dir * fltKnock * fltPower * (fltBossKnockback if bolBoss else 1.0)
		fltHealthArray[intIndex] -= fltDamage * fltPower
		# face the hit, so knockdowns fall away from it, onto their backs
		var fltFaceYaw := atan2(vc2Away.x, vc2Away.y)
		fltYawArray[intIndex] = fltFaceYaw
		fltTargetYawArray[intIndex] = fltFaceYaw
		fltStateTimeArray[intIndex] = 0.0
		if fltHealthArray[intIndex] <= 0.0:
			intStateArray[intIndex] = STATE_DEAD
			dicStats.kills += 1
			_intLyingCount += 1
			if bolBoss:
				_on_boss_killed(intIndex)
		elif bolKnockdown and (bolBossKnockdown or not bolBoss):
			intStateArray[intIndex] = STATE_DOWN
			_intLyingCount += 1
		else:
			intStateArray[intIndex] = STATE_STAGGER
	return intHits


## A boss died: the player gets fltBossKillHeal health back.
func _on_boss_killed(intIndex: int) -> void:
	dicStats.boss_kills += 1
	var fltHealed := 0.0
	if nodPlayer and nodPlayer.has_method("heal") and fltBossKillHeal > 0.0:
		fltHealed = nodPlayer.call("heal", fltBossKillHeal)
	var vc2Pos := vc2PosArray[intIndex]
	boss_killed.emit(Vector3(vc2Pos.x, fltHeightArray[intIndex], vc2Pos.y), fltHealed)


## Store a zombie's new position and advance its height, heading and stride.
func _move_to(intIndex: int, vc2NewPos: Vector2, fltSpeed: float, fltDelta: float) -> void:
	vc2PosArray[intIndex] = vc2NewPos
	fltHeightArray[intIndex] = lerpf(fltHeightArray[intIndex], objFlow.height_at(vc2NewPos), minf(1.0, fltDelta * 10.0))
	fltYawArray[intIndex] = lerp_angle(fltYawArray[intIndex], fltTargetYawArray[intIndex], minf(1.0, fltDelta * 6.0))
	# ~1.7 m per stride (longer for bigger bosses); standing zombies don't animate at all
	fltPhaseArray[intIndex] = fposmod(fltPhaseArray[intIndex] + fltSpeed * fltDelta * 0.6 / fltSizeArray[intIndex], 1.0)


# --- tiers & rendering ------------------------------------------------------

func _update_tiers(fltDelta: float) -> void:
	var intZombieCount := intCount
	var vc3Cam := nodCamera.global_position if nodCamera else Vector3.ZERO
	# small hysteresis band so zombies on the 3D boundary don't swap back and forth
	var fltNearInSq := fltNearRadius * fltNearRadius
	var fltNearOutSq := fltNearExitRadius * fltNearExitRadius
	# Between fltMidRadius and fltMidRadius + fltMidFadeBand a zombie is drawn
	# as both a billboard and a far triangle, dithered from one to the other.
	var fltMidSq := fltMidRadius * fltMidRadius
	var fltMidEnd := fltMidRadius + fltMidFadeBand
	var fltMidEndSq := fltMidEnd * fltMidEnd
	var bolAtlas := _bolAtlasReady
	var bolAnyLying := _intLyingCount > 0
	var bolBosses := _intBosses > 0
	_intNearKeyArray.resize(0)
	_intMidCount = 0
	_intFarCount = 0
	_intBossMidCount = 0
	_intBossFarCount = 0
	for intIndex in intZombieCount:
		var vc2Pos := vc2PosArray[intIndex]
		var fltScale := fltScaleArray[intIndex]

		# Blob shadow: only its ground position changes; the shader finds the
		# ground height and slope there (see zombie_blob.gdshader).
		var intBlob := intIndex * BLOB_STRIDE
		_fltBlobBufferArray[intBlob + 3] = vc2Pos.x
		_fltBlobBufferArray[intBlob + 11] = vc2Pos.y

		var fltCamDx := vc2Pos.x - vc3Cam.x
		var fltCamDz := vc2Pos.y - vc3Cam.z
		var fltDistSq := fltCamDx * fltCamDx + fltCamDz * fltCamDz
		if fltDistSq < (fltNearOutSq if intTierArray[intIndex] == TIER_NEAR else fltNearInSq):
			# rank by distance, with a head start for zombies already in 3D
			var fltRankDist := sqrt(fltDistSq)
			if intTierArray[intIndex] == TIER_NEAR:
				fltRankDist = maxf(fltRankDist - fltNearCapMargin, 0.0)
			if bolAnyLying and intStateArray[intIndex] >= STATE_DOWN:
				# lying zombies look much better in 3D than as flat sprites
				fltRankDist = maxf(fltRankDist - LYING_NEAR_BONUS, 0.0)
			if bolBosses and intBossArray[intIndex] != 0:
				fltRankDist = maxf(fltRankDist - BOSS_NEAR_BONUS, 0.0)
			_intNearKeyArray.append((int(fltRankDist * 1000.0) << INDEX_BITS) | intIndex)
			continue
		if _intAgentSlotArray[intIndex] != -1:
			continue  # fading out of 3D: drawn in the pool pass below
		if bolBosses and intBossArray[intIndex] != 0:
			_put_boss_sprite(intIndex, fltDistSq, fltMidSq, fltMidEndSq)
			continue
		var fltFrame := floorf(fltPhaseArray[intIndex] * SpriteBaker.FRAMES)
		var bolLying := false
		if bolAnyLying and intStateArray[intIndex] >= STATE_DOWN and fall_amount(intIndex) > 0.5:
			bolLying = true
			fltFrame = LYING_FRAME
		if bolAtlas and fltDistSq < fltMidEndSq:
			intTierArray[intIndex] = TIER_MID
			var fltToFar := 0.0
			if fltDistSq > fltMidSq:
				fltToFar = (sqrt(fltDistSq) - fltMidRadius) / maxf(fltMidFadeBand, 0.001)
				if not bolLying:
					_put_far(intIndex, 1.0 - fltToFar)
			# written out here (rather than _put_mid) since most zombies come through here
			var intOffset := _intMidCount * STRIDE
			_fltMidBufferArray[intOffset] = fltScale
			_fltMidBufferArray[intOffset + 3] = vc2Pos.x
			_fltMidBufferArray[intOffset + 7] = fltHeightArray[intIndex]
			_fltMidBufferArray[intOffset + 5] = fltScale
			_fltMidBufferArray[intOffset + 10] = fltScale
			_fltMidBufferArray[intOffset + 11] = vc2Pos.y
			_fltMidBufferArray[intOffset + 12] = fltFrame
			_fltMidBufferArray[intOffset + 13] = fltYawArray[intIndex]
			_fltMidBufferArray[intOffset + 14] = intVariantArray[intIndex] + fltToFar * DROP_SCALE
			_fltMidBufferArray[intOffset + 15] = fltTintSeedArray[intIndex]
			_intMidCount += 1
		else:
			intTierArray[intIndex] = TIER_FAR
			if bolLying:
				continue  # the far triangles are always upright; corpses that far away aren't missed
			var intOffset := _intFarCount * STRIDE
			_fltFarBufferArray[intOffset] = fltScale
			_fltFarBufferArray[intOffset + 3] = vc2Pos.x
			_fltFarBufferArray[intOffset + 7] = fltHeightArray[intIndex]
			_fltFarBufferArray[intOffset + 5] = fltScale
			_fltFarBufferArray[intOffset + 10] = fltScale
			_fltFarBufferArray[intOffset + 11] = vc2Pos.y
			_fltFarBufferArray[intOffset + 12] = float(intIndex % 97) / 97.0
			_fltFarBufferArray[intOffset + 13] = float(intIndex % 7) / 7.0 * 0.6
			_fltFarBufferArray[intOffset + 14] = intVariantArray[intIndex]
			_fltFarBufferArray[intOffset + 15] = fltTintSeedArray[intIndex]
			_intFarCount += 1

	# Closest intNearCap candidates get a 3D body; the overflow stays sprites.
	_intNearKeyArray.sort()
	var intUsed := mini(_intNearKeyArray.size(), intNearCap)
	var intFreeSlot := 0
	var intNearShown := 0
	for intRank in _intNearKeyArray.size():
		var intIndex := _intNearKeyArray[intRank] & INDEX_MASK
		if intRank < intUsed and _intAgentSlotArray[intIndex] == -1:
			while intFreeSlot < MAX_NEAR and _intSlotAgentArray[intFreeSlot] != -1:
				intFreeSlot += 1
			if intFreeSlot < MAX_NEAR:
				var intSlot := intFreeSlot
				_intSlotAgentArray[intSlot] = intIndex
				_intAgentSlotArray[intIndex] = intSlot
				fltFadeArray[intIndex] = 0.0 if _sprites_ready(intIndex) else 1.0
				var nodZombie := _nodNearPoolArray[intSlot]
				var resModels := _roster_of(intIndex)
				if resModels and intVariantArray[intIndex] < resModels.appearance_count():
					nodZombie.set_appearance(resModels, intVariantArray[intIndex])
				nodZombie.set_tint_seed(fltTintSeedArray[intIndex])
				nodZombie.set_body_scale(fltScaleArray[intIndex])
				nodZombie.set_fade(fltFadeArray[intIndex])
				nodZombie.visible = true
				dicStats.near_entries += 1
		if intRank < intUsed and _intAgentSlotArray[intIndex] != -1:
			intTierArray[intIndex] = TIER_NEAR
			_intNearStampArray[intIndex] = _intFrame
			intNearShown += 1
		elif _intAgentSlotArray[intIndex] == -1:
			# in range but over the cap (or the pool is full): a sprite
			intTierArray[intIndex] = TIER_MID
			if _sprites_ready(intIndex):
				_put_mid(intIndex, 0.0)
			else:
				_put_far(intIndex, 0.0)

	# Pooled 3D zombies: fade in while near, fade out (back into the
	# billboard) after leaving, then free the slot.
	var fltFadeStep := fltDelta / maxf(fltNearFadeTime, 0.001) if bolAtlas else 1.0
	for intSlot in MAX_NEAR:
		var intAgent := _intSlotAgentArray[intSlot]
		if intAgent == -1:
			continue
		var nodZombie := _nodNearPoolArray[intSlot]
		if intAgent >= intZombieCount:
			_intSlotAgentArray[intSlot] = -1
			nodZombie.visible = false
			continue
		var bolWanted := _intNearStampArray[intAgent] == _intFrame
		var fltOldFade := fltFadeArray[intAgent]
		var fltSlotStep := fltFadeStep if not bolBosses or intBossArray[intAgent] == 0 else (fltDelta / maxf(fltNearFadeTime, 0.001) if _bolBossAtlasReady else 1.0)
		var fltFade := minf(fltOldFade + fltSlotStep, 1.0) if bolWanted else maxf(fltOldFade - fltSlotStep, 0.0)
		fltFadeArray[intAgent] = fltFade
		if fltFade <= 0.0 and not bolWanted:
			# Fade-out finished: the billboard takes over completely, this
			# same frame. (Freeing the slot without drawing the billboard
			# left the zombie invisible for one frame: a flicker at the end
			# of every fade back to billboard.)
			_intSlotAgentArray[intSlot] = -1
			_intAgentSlotArray[intAgent] = -1
			nodZombie.visible = false
			intTierArray[intAgent] = TIER_MID
			if _sprites_ready(intAgent):
				_put_mid(intAgent, 0.0)
			else:
				_put_far(intAgent, 0.0)
			continue
		if fltFade != fltOldFade:
			nodZombie.set_fade(fltFade)
		var vc2Pos := vc2PosArray[intAgent]
		nodZombie.transform = Transform3D(Basis(Vector3.UP, fltYawArray[intAgent]), Vector3(vc2Pos.x, fltHeightArray[intAgent], vc2Pos.y))
		_show_reaction(nodZombie, intAgent)
		if fltFade < 1.0:
			_put_mid(intAgent, fltFade)  # the billboard shows the pixels the body doesn't
		if not bolWanted:
			intTierArray[intAgent] = TIER_MID

	RenderingServer.multimesh_set_buffer(_resMidMultiMesh.get_rid(), _fltMidBufferArray)
	_resMidMultiMesh.visible_instance_count = _intMidCount
	RenderingServer.multimesh_set_buffer(_resFarMultiMesh.get_rid(), _fltFarBufferArray)
	_resFarMultiMesh.visible_instance_count = _intFarCount
	RenderingServer.multimesh_set_buffer(_resBlobMultiMesh.get_rid(), _fltBlobBufferArray)
	_resBlobMultiMesh.visible_instance_count = intZombieCount
	if bolBosses or _resBossMidMultiMesh.visible_instance_count + _resBossFarMultiMesh.visible_instance_count > 0:
		RenderingServer.multimesh_set_buffer(_resBossMidMultiMesh.get_rid(), _fltBossMidBufferArray)
		_resBossMidMultiMesh.visible_instance_count = _intBossMidCount
		RenderingServer.multimesh_set_buffer(_resBossFarMultiMesh.get_rid(), _fltBossFarBufferArray)
		_resBossFarMultiMesh.visible_instance_count = _intBossFarCount
	dicStats.near = intNearShown
	dicStats.mid = _intMidCount + _intBossMidCount
	dicStats.far = _intFarCount + _intBossFarCount
	dicStats.boss_mid = _intBossMidCount
	dicStats.boss_far = _intBossFarCount


## Whether zombie intIndex has sprites to show (its bake loaded).
func _sprites_ready(intIndex: int) -> bool:
	return _bolBossAtlasReady if intBossArray[intIndex] != 0 else _bolAtlasReady


## A boss outside the 3D range: a billboard, a far triangle, or both while
## dithering from one to the other (the same rules as the normal zombies'
## loop in _update_tiers, into the boss MultiMeshes).
func _put_boss_sprite(intIndex: int, fltDistSq: float, fltMidSq: float, fltMidEndSq: float) -> void:
	var bolLying := intStateArray[intIndex] >= STATE_DOWN and fall_amount(intIndex) > 0.5
	if _bolBossAtlasReady and fltDistSq < fltMidEndSq:
		intTierArray[intIndex] = TIER_MID
		var fltToFar := 0.0
		if fltDistSq > fltMidSq:
			fltToFar = (sqrt(fltDistSq) - fltMidRadius) / maxf(fltMidFadeBand, 0.001)
			if not bolLying:
				_put_far(intIndex, 1.0 - fltToFar)
		_put_mid(intIndex, fltToFar)
	else:
		intTierArray[intIndex] = TIER_FAR
		if not bolLying:
			_put_far(intIndex, 0.0)


## Pose a 3D zombie for what its agent is doing: walking, grabbing at the
## player, reeling from a hit, or falling, lying and getting up.
func _show_reaction(nodZombie: Zombie, intIndex: int) -> void:
	var intState := intStateArray[intIndex]
	var fltTime := fltStateTimeArray[intIndex]
	if intState == STATE_CHASE and fltTime > GRAB_DELAY:
		# has hold: claw at the player, starting from the reach so it
		# eases in (the attack loop starts with both arms forward)
		var fltSpeed := fltAttackSpeed * (fltBossAttackSpeed if intBossArray[intIndex] != 0 else 1.0)
		nodZombie.set_reaction(Zombie.REACT_ATTACK, fposmod((fltTime - GRAB_DELAY) * fltSpeed, 1.0), 0.0)
	elif intState == STATE_CHASE and fltTime > 0.0:
		nodZombie.set_reaction(Zombie.REACT_REACH, fposmod(_fltTime * 0.9 + fltTintSeedArray[intIndex], 1.0), 0.0)
	elif intState == STATE_STAGGER:
		nodZombie.set_reaction(Zombie.REACT_STAGGER, minf(fltTime / STAGGER_TIME, 1.0), 0.0)
	elif intState >= STATE_DOWN:
		var fltFall := fall_amount(intIndex)
		if fltTime < FALL_TIME:
			# going over: arms flung up as in the stagger
			nodZombie.set_reaction(Zombie.REACT_STAGGER, 0.5, fltFall)
		else:
			# lying (dead ones stop twitching)
			var fltTwitch := fposmod(_fltTime / ZombieAnimations.FALLEN_LENGTH + fltTintSeedArray[intIndex], 1.0) if intState == STATE_DOWN else 0.25
			nodZombie.set_reaction(Zombie.REACT_FALLEN, fltTwitch, fltFall)
	else:
		nodZombie.set_reaction(Zombie.REACT_WALK, fltPhaseArray[intIndex], 0.0)


## Add a billboard for zombie intIndex. fltDrop (0..1) is the share of its
## pixels it leaves out, for the dithered cross-fade (see zombie_dither.gdshaderinc).
## Bosses go into the boss MultiMesh.
func _put_mid(intIndex: int, fltDrop: float) -> void:
	var bolBoss := intBossArray[intIndex] != 0
	if (_intBossMidCount >= MAX_BOSSES) if bolBoss else (_intMidCount >= MAX_ZOMBIES):
		return
	var fltBufferArray := _fltBossMidBufferArray if bolBoss else _fltMidBufferArray
	var vc2Pos := vc2PosArray[intIndex]
	var fltScale := fltScaleArray[intIndex]
	var intOffset := (_intBossMidCount if bolBoss else _intMidCount) * STRIDE
	var fltFrame := floorf(fltPhaseArray[intIndex] * SpriteBaker.FRAMES)
	if intStateArray[intIndex] >= STATE_DOWN and fall_amount(intIndex) > 0.5:
		fltFrame = LYING_FRAME
	_write_instance(fltBufferArray, intOffset, vc2Pos, fltHeightArray[intIndex], fltScale, Color(fltFrame,
			fltYawArray[intIndex], intVariantArray[intIndex] + fltDrop * DROP_SCALE, fltTintSeedArray[intIndex]))
	if bolBoss:
		_intBossMidCount += 1
	else:
		_intMidCount += 1


## Add a far triangle for zombie intIndex, leaving out fltDrop of its pixels.
func _put_far(intIndex: int, fltDrop: float) -> void:
	var bolBoss := intBossArray[intIndex] != 0
	if (_intBossFarCount >= MAX_BOSSES) if bolBoss else (_intFarCount >= MAX_ZOMBIES):
		return
	var fltBufferArray := _fltBossFarBufferArray if bolBoss else _fltFarBufferArray
	var intOffset := (_intBossFarCount if bolBoss else _intFarCount) * STRIDE
	_write_instance(fltBufferArray, intOffset, vc2PosArray[intIndex], fltHeightArray[intIndex], fltScaleArray[intIndex],
			Color(float(intIndex % 97) / 97.0, float(intIndex % 7) / 7.0 * 0.6,
			intVariantArray[intIndex] + fltDrop * DROP_SCALE, fltTintSeedArray[intIndex]))
	if bolBoss:
		_intBossFarCount += 1
	else:
		_intFarCount += 1


## One MultiMesh instance: uniform scale, position, and 4 floats of custom data.
## (Packed arrays are passed by reference, so this writes into the buffer.)
static func _write_instance(fltBufferArray: PackedFloat32Array, intOffset: int, vc2Pos: Vector2, fltHeight: float,
		fltScale: float, colCustom: Color) -> void:
	fltBufferArray[intOffset] = fltScale
	fltBufferArray[intOffset + 3] = vc2Pos.x
	fltBufferArray[intOffset + 5] = fltScale
	fltBufferArray[intOffset + 7] = fltHeight
	fltBufferArray[intOffset + 10] = fltScale
	fltBufferArray[intOffset + 11] = vc2Pos.y
	fltBufferArray[intOffset + 12] = colCustom.r
	fltBufferArray[intOffset + 13] = colCustom.g
	fltBufferArray[intOffset + 14] = colCustom.b
	fltBufferArray[intOffset + 15] = colCustom.a


func _on_baked(resResult: SpriteBake) -> void:
	var resAlbedo := resResult.albedo_texture() if resResult else null
	var resNormal := resResult.normal_texture() if resResult else null
	if resAlbedo == null or resNormal == null:
		dicStats.atlas = "unavailable (only 3D zombies are drawn)"
		return
	_apply_sprite_size(resResult.fltSpriteWidth, resResult.fltSpriteHeight)
	for resMaterial in [_resBillboardMaterial, _resFarMaterial]:
		resMaterial.set_shader_parameter("albedo_atlas", resAlbedo)
		resMaterial.set_shader_parameter("normal_atlas", resNormal)
	_nodFarInstance.visible = true
	_bolAtlasReady = true
	dicStats.atlas = "ready"
	if not _has_boss_models():
		# bosses are scaled-up normal zombies for now: same sprites
		_set_boss_sprites(resResult)


## Give the boss billboards and far triangles their sprites, sized to the
## bake (null: bosses are only drawn in 3D).
func _set_boss_sprites(resBake: SpriteBake) -> void:
	var resAlbedo := resBake.albedo_texture() if resBake else null
	var resNormal := resBake.normal_texture() if resBake else null
	if resAlbedo == null or resNormal == null:
		_bolBossAtlasReady = false
		_nodBossFarInstance.visible = false
		return
	_resBossQuad.size = Vector2(resBake.fltSpriteWidth, resBake.fltSpriteHeight)
	_resBossQuad.center_offset = Vector3(0, resBake.fltSpriteHeight * 0.5, 0)
	_resBossFarMaterial.set_shader_parameter("sprite_width", resBake.fltSpriteWidth)
	_resBossFarMaterial.set_shader_parameter("sprite_height", resBake.fltSpriteHeight)
	_resBossFarMultiMesh.mesh = _make_triangle_mesh(resBake.fltSpriteWidth, resBake.fltSpriteHeight)
	for resMaterial in [_resBossBillboardMaterial, _resBossFarMaterial]:
		resMaterial.set_shader_parameter("albedo_atlas", resAlbedo)
		resMaterial.set_shader_parameter("normal_atlas", resNormal)
	_nodBossFarInstance.visible = true
	_bolBossAtlasReady = true


func _build_render() -> void:
	_resDebugOverlay = StandardMaterial3D.new()
	_resDebugOverlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_resDebugOverlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_resDebugOverlay.albedo_color = Color(1.0, 0.15, 0.1, 0.6)

	_intSlotAgentArray.resize(MAX_NEAR)
	_intSlotAgentArray.fill(-1)
	for intIndex in MAX_NEAR:
		var nodZombie := ZOMBIE_SCENE.instantiate() as Zombie
		nodZombie.visible = false
		add_child(nodZombie)
		_nodNearPoolArray.append(nodZombie)

	_resQuad = QuadMesh.new()
	_resBillboardMaterial = _make_billboard_material()
	_resMidMultiMesh = _make_multimesh(_resQuad, MAX_ZOMBIES)
	_make_instance(_resMidMultiMesh, _resBillboardMaterial)
	_fltMidBufferArray.resize(MAX_ZOMBIES * STRIDE)

	_resFarMaterial = _make_far_material()
	_resFarMultiMesh = _make_multimesh(ArrayMesh.new(), MAX_ZOMBIES)
	_nodFarInstance = _make_instance(_resFarMultiMesh, _resFarMaterial)
	_fltFarBufferArray.resize(MAX_ZOMBIES * STRIDE)
	var resDefaultBake := SpriteBake.new()
	_apply_sprite_size(resDefaultBake.fltSpriteWidth, resDefaultBake.fltSpriteHeight)

	# The bosses' own billboards and far triangles (bigger sprites, own bake).
	_resBossQuad = QuadMesh.new()
	_resBossBillboardMaterial = _make_billboard_material()
	_resBossMidMultiMesh = _make_multimesh(_resBossQuad, MAX_BOSSES)
	_make_instance(_resBossMidMultiMesh, _resBossBillboardMaterial)
	_fltBossMidBufferArray.resize(MAX_BOSSES * STRIDE)
	_resBossFarMaterial = _make_far_material()
	_resBossFarMultiMesh = _make_multimesh(ArrayMesh.new(), MAX_BOSSES)
	_nodBossFarInstance = _make_instance(_resBossFarMultiMesh, _resBossFarMaterial)
	_nodBossFarInstance.visible = false
	_fltBossFarBufferArray.resize(MAX_BOSSES * STRIDE)

	var resBlobPlane := PlaneMesh.new()
	resBlobPlane.size = Vector2.ONE
	_resBlobMaterial = ShaderMaterial.new()
	_resBlobMaterial.shader = load("res://shaders/zombie_blob.gdshader")
	_update_blob_ground()
	_resBlobMultiMesh = _make_multimesh(resBlobPlane, MAX_ZOMBIES, false)
	_make_instance(_resBlobMultiMesh, _resBlobMaterial)
	_fltBlobBufferArray.resize(MAX_ZOMBIES * BLOB_STRIDE)

	# The far tier shows images from the baked atlas, so it appears once
	# the bake finishes (a second or two after start).
	_nodFarInstance.visible = false


func _make_billboard_material() -> ShaderMaterial:
	var resMaterial := ShaderMaterial.new()
	resMaterial.shader = load("res://shaders/zombie_billboard.gdshader")
	resMaterial.set_shader_parameter("frames", float(SpriteBaker.FRAMES))
	resMaterial.set_shader_parameter("cols", float(SpriteBaker.COLS))
	resMaterial.set_shader_parameter("rows", float(SpriteBaker.ROWS))
	resMaterial.set_shader_parameter("lying_cell", Vector2(SpriteBaker.FAR_POSE_CELL))
	_copy_tint_params(resMaterial)
	return resMaterial


func _make_far_material() -> ShaderMaterial:
	var resMaterial := ShaderMaterial.new()
	resMaterial.shader = load("res://shaders/zombie_far.gdshader")
	resMaterial.set_shader_parameter("cols", float(SpriteBaker.COLS))
	resMaterial.set_shader_parameter("rows", float(SpriteBaker.ROWS))
	resMaterial.set_shader_parameter("pose_col", float(SpriteBaker.FAR_POSE_CELL.x))
	resMaterial.set_shader_parameter("pose_row", float(SpriteBaker.FAR_POSE_CELL.y))
	resMaterial.set_shader_parameter("pose_count", float(SpriteBaker.FAR_POSES))
	_copy_tint_params(resMaterial)
	resMaterial.set_shader_parameter("grow_start", fltMidRadius)
	return resMaterial


## Hand the ground grid (heights and slopes) to the blob shadow shader.
func _update_blob_ground() -> void:
	_resBlobMaterial.set_shader_parameter("ground_map", objFlow.ground_texture())
	_resBlobMaterial.set_shader_parameter("ground_origin", objFlow.vc2Origin)
	_resBlobMaterial.set_shader_parameter("ground_cell_size", objFlow.fltCellSize)


## The sprites use the tint groups the importer found for the body
## material, so their colours match the 3D zombies.
func _copy_tint_params(resMaterial: ShaderMaterial) -> void:
	var resBody := resRoster.resMaterial if resRoster else null
	if not resBody is ShaderMaterial:
		return
	for strParam in ["tint_ids", "tint_group_count", "tint_base", "tint_colors", "tint_color_count", "tint_variation"]:
		var objValue = resBody.get_shader_parameter(strParam)
		if objValue != null:
			resMaterial.set_shader_parameter(strParam, objValue)


func _make_multimesh(resMesh: Mesh, intInstances: int, bolCustomData := true) -> MultiMesh:
	var resMultiMesh := MultiMesh.new()
	resMultiMesh.transform_format = MultiMesh.TRANSFORM_3D
	resMultiMesh.use_custom_data = bolCustomData
	resMultiMesh.mesh = resMesh
	resMultiMesh.instance_count = intInstances
	resMultiMesh.visible_instance_count = 0
	# Fixed bounds: skips recomputing them on every buffer upload, and the
	# vertex shaders move geometry anyway.
	var fltBig := fltArenaHalf * 4.0
	resMultiMesh.custom_aabb = AABB(Vector3(-fltBig, -5.0, -fltBig), Vector3(fltBig * 2.0, 20.0, fltBig * 2.0))
	return resMultiMesh


func _make_instance(resMultiMesh: MultiMesh, resMaterial: Material) -> MultiMeshInstance3D:
	var nodInstance := MultiMeshInstance3D.new()
	nodInstance.multimesh = resMultiMesh
	nodInstance.material_override = resMaterial
	nodInstance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(nodInstance)
	return nodInstance


## Size the billboards and far triangles to the bake: each sprite cell covers
## fltWidth x fltHeight metres in game.
func _apply_sprite_size(fltWidth: float, fltHeight: float) -> void:
	_resQuad.size = Vector2(fltWidth, fltHeight)
	_resQuad.center_offset = Vector3(0, fltHeight * 0.5, 0)
	_resFarMaterial.set_shader_parameter("sprite_width", fltWidth)
	_resFarMaterial.set_shader_parameter("sprite_height", fltHeight)
	_resFarMultiMesh.mesh = _make_triangle_mesh(fltWidth, fltHeight)


## One triangle big enough to hold a whole sprite cell: it is twice the
## cell's height, and at half its height still a little wider than the cell,
## so the zombie image fits in the bottom half.
func _make_triangle_mesh(fltWidth: float, fltHeight: float) -> ArrayMesh:
	var fltHalfWidth := fltWidth * 1.05
	var objSurfaceArray := []
	objSurfaceArray.resize(Mesh.ARRAY_MAX)
	objSurfaceArray[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-fltHalfWidth, 0.0, 0.0), Vector3(fltHalfWidth, 0.0, 0.0), Vector3(0.0, 2.0 * fltHeight, 0.0)])
	objSurfaceArray[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	var resMesh := ArrayMesh.new()
	resMesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, objSurfaceArray)
	return resMesh

