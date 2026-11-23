class_name Horde
extends Node3D
## The zombie crowd: simulation plus three render tiers.
##
## Zombies are plain data in packed arrays, not nodes, so hundreds cost little.
## Each frame:
##   1. Simulate: follow the flow field (or wander if the player is far),
##      push apart from neighbours, slide along obstacles. Zombies beyond
##      mid_radius only think every 4th frame, at 4x the timestep.
##   2. Pick a tier by distance from the camera:
##        near  -> full 3D zombie.tscn from a fixed pool (closest near_cap)
##        mid   -> flipbook billboard, one MultiMesh
##        far   -> one triangle carrying a posed zombie image, top gently
##                 swaying, one MultiMesh
##      plus FILLER_COUNT far triangles beyond the arena that are never simulated.
## All tiers share the same position, heading, walk phase, model and tint
## seed, so a zombie keeps its look and stride when it changes tier. Sprites
## come from SpriteBaker: one texture-array layer per model.

const MAX_ZOMBIES := 4000
const MAX_NEAR := 128
const FILLER_COUNT := 3000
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

const ZOMBIE_SCENE := preload("res://zombies/zombie.tscn")
const BAKER_SCENE := preload("res://zombies/sprite_baker.tscn")

const STATE_IDLE := 0
const STATE_CHASE := 1
const TIER_NEAR := 0
const TIER_MID := 1
const TIER_FAR := 2

@export var initial_count := 600
## The zombie models to spawn. Each zombie picks one at random.
@export var roster: ZombieRoster = preload("res://zombies/zombie_roster.tres")
## Within this many metres of the camera a zombie is drawn in full 3D...
@export var near_radius := 9.0
## ...but never more than this many at once (the closest ones win).
@export var near_cap := 32
## Beyond this a zombie is a far triangle instead of a flipbook sprite.
@export var mid_radius := 55.0
## Idle zombies start chasing inside this radius of the player.
@export var aggro_radius := 35.0
## Personal space between zombies. Zombies within crowd_space_radius of the
## player (roughly the 3D range) keep the wider spacing and queue behind each
## other, so the crowd around you reads as individuals instead of a clump.
## Further out zombies only do cheap spacing, since they're sprites anyway.
@export var separation_radius := 0.8
@export var separation_radius_near := 1.1
@export var crowd_space_radius := 12.0
## Chasing zombies stop this far from the player instead of piling in.
@export var stop_distance := 1.3

var arena_half := 80.0
var obstacles: Array[Rect2] = []
var player: Node3D
var camera: Camera3D
var debug_tint := false

var count := 0
var pos := PackedVector2Array()  ## XZ position
var ypos := PackedFloat32Array()  ## height, eased toward the ground grid
var vel := PackedVector2Array()
var yaw := PackedFloat32Array()  ## heading, 0 faces -Z
var speed := PackedFloat32Array()
var phase := PackedFloat32Array()  ## walk cycle 0..1
var scale_v := PackedFloat32Array()
var state := PackedByteArray()
var tier := PackedByteArray()
var variant := PackedByteArray()  ## model index in the roster
var tint_seed := PackedFloat32Array()  ## picks clothing colours, see zombie_tint.gdshaderinc

var flow: FlowField
var stats := {
	"near": 0, "mid": 0, "far": 0, "chasing": 0,
	"sim_ms": 0.0, "tier_ms": 0.0, "flow_ms": 0.0,
	"atlas": "baking",
}

var _rng := RandomNumberGenerator.new()
var _frame := 0
var _time := 0.0
var _hash_w := 0
var _keys := PackedInt64Array()
var _cell_start := PackedInt32Array()
var _cell_end := PackedInt32Array()
var _near_keys := PackedInt64Array()

var _near_pool: Array[Zombie] = []
## Which agent each pooled 3D zombie shows (-1 = free), and the reverse.
## Assignments stick while an agent stays near, so meshes only swap when a
## new zombie enters the 3D range.
var _slot_agent := PackedInt32Array()
var _agent_slot := PackedInt32Array()
var _near_stamp := PackedInt32Array()
var _mid_mm: MultiMesh
var _far_mm: MultiMesh
var _far_inst: MultiMeshInstance3D
var _filler_inst: MultiMeshInstance3D
var _mid_buf := PackedFloat32Array()
var _far_buf := PackedFloat32Array()
var _billboard_mat: ShaderMaterial
var _far_mat: ShaderMaterial
var _filler_mat: ShaderMaterial
var _debug_overlay: StandardMaterial3D
var _atlas_ready := false


func _ready() -> void:
	_rng.seed = 4242
	flow = FlowField.new(arena_half, 1.0)
	for r in obstacles:
		flow.block_rect(r.grow(0.4))
	_hash_w = int(ceil(arena_half * 2.0 / HASH_CELL)) + 1
	_cell_start.resize(_hash_w * _hash_w)
	_cell_end.resize(_hash_w * _hash_w)
	_build_render()
	set_count(initial_count)
	flow.request_target(_player_xz())

	_load_or_bake_sprites()
	_bake_terrain()


## Sample the level's ground heights once its collision is in the physics
## world, so zombies follow ramps, stairs and terraces.
func _bake_terrain() -> void:
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	flow.bake_heights(get_world_3d().direct_space_state)
	for i in count:
		ypos[i] = flow.height_at(pos[i])


## Use the saved bake if it matches the roster, otherwise bake in memory.
func _load_or_bake_sprites() -> void:
	if ResourceLoader.exists(SpriteBaker.BAKED_PATH):
		var saved := load(SpriteBaker.BAKED_PATH) as SpriteBake
		if SpriteBaker.matches(saved, roster):
			_on_baked(saved)
			stats.atlas = "loaded"
			return
		push_warning("Saved zombie sprites don't match the roster; baking at startup. Run zombies/sprite_baker.tscn to fix.")
	var baker := BAKER_SCENE.instantiate() as SpriteBaker
	baker.roster = roster
	add_child(baker)
	var result: SpriteBake = await baker.bake()
	baker.queue_free()
	_on_baked(result)


func _exit_tree() -> void:
	if flow:
		flow.finish()


func _process(delta: float) -> void:
	step(minf(delta, 0.05))


## One simulation + render update. Public so the benchmark can drive it.
func step(dt: float) -> void:
	_time += dt
	_frame += 1
	var t0 := Time.get_ticks_usec()
	flow.request_target(_player_xz())
	_simulate(dt)
	var t1 := Time.get_ticks_usec()
	_update_tiers()
	var t2 := Time.get_ticks_usec()
	stats.sim_ms = (t1 - t0) / 1000.0
	stats.tier_ms = (t2 - t1) / 1000.0
	stats.flow_ms = flow.last_build_ms


func set_count(n: int) -> void:
	n = clampi(n, 0, MAX_ZOMBIES)
	var old := count
	pos.resize(n)
	ypos.resize(n)
	vel.resize(n)
	yaw.resize(n)
	speed.resize(n)
	phase.resize(n)
	scale_v.resize(n)
	state.resize(n)
	tier.resize(n)
	variant.resize(n)
	tint_seed.resize(n)
	_agent_slot.resize(n)
	_near_stamp.resize(n)
	var pp := _player_xz()
	for i in range(old, n):
		var p := Vector2.ZERO
		for attempt in 40:
			p = Vector2(_rng.randf_range(-arena_half + 2.0, arena_half - 2.0),
					_rng.randf_range(-arena_half + 2.0, arena_half - 2.0))
			if p.distance_to(pp) > 20.0 and not flow.is_blocked(p):
				break
		pos[i] = p
		ypos[i] = flow.height_at(p)
		vel[i] = Vector2.ZERO
		yaw[i] = _rng.randf() * TAU
		# a few runners keep things tense
		speed[i] = 3.4 if _rng.randf() < 0.05 else _rng.randf_range(1.0, 2.2)
		phase[i] = _rng.randf()
		scale_v[i] = _rng.randf_range(0.9, 1.08)
		state[i] = STATE_IDLE
		tier[i] = TIER_FAR
		variant[i] = roster.pick(_rng) if roster else 0
		tint_seed[i] = _rng.randf()
		_agent_slot[i] = -1
		_near_stamp[i] = -1
	count = n
	_keys.resize(n)


func set_debug_tint(on: bool) -> void:
	debug_tint = on
	_billboard_mat.set_shader_parameter("debug_tint", on)
	_far_mat.set_shader_parameter("debug_tint", on)
	_filler_mat.set_shader_parameter("debug_tint", on)
	for m in _near_pool:
		m.set_debug_overlay(_debug_overlay if on else null)


## For tests: (median, 5th percentile) distance from each zombie within
## crowd_space_radius of the player to its nearest neighbour.
func nearest_gap_stats() -> Vector2:
	var pp := _player_xz()
	var gaps := PackedFloat32Array()
	var lim2 := crowd_space_radius * crowd_space_radius
	for i in count:
		if pos[i].distance_squared_to(pp) > lim2:
			continue
		var best := INF
		for j in count:
			if j != i:
				best = minf(best, pos[i].distance_squared_to(pos[j]))
		gaps.append(sqrt(best))
	if gaps.is_empty():
		return Vector2.ZERO
	gaps.sort()
	return Vector2(gaps[gaps.size() / 2], gaps[gaps.size() / 20])


func _player_xz() -> Vector2:
	if player == null:
		return Vector2.ZERO
	var p := player.global_position
	return Vector2(p.x, p.z)


# --- simulation -------------------------------------------------------------

func _simulate(dt: float) -> void:
	var n := count
	if n == 0:
		return
	var half := arena_half
	var inv_cell := 1.0 / HASH_CELL
	var hw := _hash_w

	# Spatial hash: sort (cell << INDEX_BITS | index) keys natively, then
	# record where each cell's run starts and ends in the sorted keys.
	for i in n:
		var p := pos[i]
		var cx := clampi(int((p.x + half) * inv_cell), 0, hw - 1)
		var cy := clampi(int((p.y + half) * inv_cell), 0, hw - 1)
		_keys[i] = ((cy * hw + cx) << INDEX_BITS) | i
	_keys.sort()
	_cell_start.fill(0)
	_cell_end.fill(0)
	var prev_cell := -1
	for j in n:
		var c := _keys[j] >> INDEX_BITS
		if c != prev_cell:
			_cell_start[c] = j
			if prev_cell != -1:
				_cell_end[prev_cell] = j
			prev_cell = c
	if prev_cell != -1:
		_cell_end[prev_cell] = n

	var pp := _player_xz()
	var space2 := crowd_space_radius * crowd_space_radius
	var stop2 := stop_distance * stop_distance
	var aggro2 := aggro_radius * aggro_radius
	var lose := aggro_radius * 1.6
	var lose2 := lose * lose
	var mid2 := mid_radius * mid_radius
	var slice4 := _frame & 3
	var slice2 := _frame & 1
	var contact := 0
	var chasing := 0

	for i in n:
		var p := pos[i]
		var to_p := pp - p
		var d2 := to_p.length_squared()
		var st := state[i]
		if st == STATE_IDLE and d2 < aggro2:
			st = STATE_CHASE
			state[i] = st
		elif st == STATE_CHASE and d2 > lose2:
			st = STATE_IDLE
			state[i] = st
		if st == STATE_CHASE:
			chasing += 1

		# Behaviour is tiered by distance from the player, like rendering:
		#   close (< crowd_space_radius): every frame, full spacing and queueing
		#   mid   (< mid_radius): every other frame, cheap spacing (own cell,
		#         3 neighbours), head for the player
		#   far:  a quarter per frame, no spacing, head for the player
		# The timestep scales to match how often a zombie thinks.
		var close := d2 < space2
		var h := dt
		var max_n := MAX_NEIGHBOURS
		if d2 > mid2:
			if (i & 3) != slice4:
				continue
			h = dt * 4.0
			max_n = 0
		elif not close:
			if (i & 1) != slice2:
				continue
			h = dt * 2.0
			max_n = 3
		elif vel[i].length_squared() < 0.04 and (i & 1) != slice2:
			continue  # close but standing in the queue: every other frame is plenty
		elif vel[i].length_squared() < 0.04:
			h = dt * 2.0

		# Where this zombie wants to go. Heading for the player uses the
		# flow field: it's one lookup in a map that's already built, as cheap
		# as a straight line, and it stops zombies jamming against walls.
		var desired := Vector2.ZERO
		if st == STATE_CHASE:
			if d2 < stop2:
				desired = Vector2.ZERO  # in arm's reach: stop (attacks come in step 2)
			elif d2 < 9.0:
				desired = to_p / sqrt(d2)
			else:
				desired = flow.sample(p)
		elif i % 3 != 0:
			# Idle: mill about slowly wherever they are (on any level) until
			# the player comes within aggro_radius. Every third one just stands.
			var a := float(i) * 2.39996 + sin(_time * 0.13 + float(i)) * 2.5
			desired = Vector2(cos(a), sin(a)) * 0.25 / speed[i]

		# Separation. Close zombies check the 2x2 hash cells around them and
		# also look for someone directly ahead; mid zombies check their own
		# cell only.
		var r := separation_radius_near if close else separation_radius
		var r2 := r * r
		var ahead2 := r2 * 2.25  # 1.5 r
		var push := Vector2.ZERO
		var found := 0
		var blocked := false
		if max_n > 0:
			var fx := (p.x + half) * inv_cell
			var fy := (p.y + half) * inv_cell
			var cx0 := clampi(int(fx - 0.5), 0, hw - 2) if close else clampi(int(fx), 0, hw - 1)
			var cy0 := clampi(int(fy - 0.5), 0, hw - 2) if close else clampi(int(fy), 0, hw - 1)
			var span := 2 if close else 1
			for oy in span:
				var row := (cy0 + oy) * hw + cx0
				for ox in span:
					var j := _cell_start[row + ox]
					var e := _cell_end[row + ox]
					while j < e and found < max_n:
						var other := _keys[j] & INDEX_MASK
						j += 1
						if other == i:
							continue
						if absf(ypos[other] - ypos[i]) > 1.0:
							continue  # on another level (above or below a ledge)
						var dv := p - pos[other]
						var dd := dv.length_squared()
						if dd < r2 and dd > 0.000001:
							var dist := sqrt(dd)
							push += dv * ((r - dist) / dist)
							found += 1
						# someone close in front of us (dv points from them to us)
						if close and dd < ahead2 and -dv.dot(desired) > 0.7 * sqrt(dd):
							blocked = true
		# Queue instead of shoving. A chasing zombie doesn't step into a
		# hash cell that is already full, and a close zombie also waits when
		# someone is right in front of it. Without this the back rows push
		# the front rows together and the crowd packs into a blob.
		if st == STATE_CHASE and d2 > stop2 + 1.0:
			var cell_cap := CELL_CAP_CLOSE if close else CELL_CAP_MID
			var look := p + desired * HASH_CELL * 0.75
			var lcx := clampi(int((look.x + half) * inv_cell), 0, hw - 1)
			var lcy := clampi(int((look.y + half) * inv_cell), 0, hw - 1)
			var lc := lcy * hw + lcx
			var own := clampi(int((p.y + half) * inv_cell), 0, hw - 1) * hw + clampi(int((p.x + half) * inv_cell), 0, hw - 1)
			var ahead_full := (_cell_end[lc] - _cell_start[lc]) >= cell_cap if lc != own \
					else (_cell_end[own] - _cell_start[own]) > cell_cap
			if blocked or ahead_full:
				desired = Vector2.ZERO
		desired *= speed[i]
		var v := vel[i].lerp(desired, minf(1.0, h * 3.0))

		# Don't keep walking into the zombie in front: drop the part of our
		# velocity that points against the separation push. This is what
		# stops a chasing crowd from compressing into one blob.
		var pl2 := push.length_squared()
		if pl2 > 0.0001:
			var pn := push / sqrt(pl2)
			var into := v.dot(pn)
			if into < 0.0:
				v -= pn * into

		# The player plows through: zombies in contact get shoved aside.
		if d2 < 0.81:
			contact += 1
			var dist := sqrt(maxf(d2, 0.0001))
			push -= to_p * ((0.9 - dist) / dist) * 0.8

		var np := p + v * h + push * 0.8
		if flow.move_blocked(p, np):
			var nx := Vector2(np.x, p.y)
			var ny := Vector2(p.x, np.y)
			if not flow.move_blocked(p, nx):
				np = nx
			elif not flow.move_blocked(p, ny):
				np = ny
			else:
				np = p
		np.x = clampf(np.x, -half + 0.5, half - 0.5)
		np.y = clampf(np.y, -half + 0.5, half - 0.5)
		pos[i] = np
		ypos[i] = lerpf(ypos[i], flow.height_at(np), minf(1.0, h * 10.0))
		vel[i] = v
		var spd := v.length()
		if spd > 0.05:
			yaw[i] = lerp_angle(yaw[i], atan2(-v.x, -v.y), minf(1.0, h * 6.0))
		# ~1.7 m per stride; standing zombies don't animate at all
		phase[i] = fposmod(phase[i] + spd * h * 0.6, 1.0)

	stats.chasing = chasing
	if player:
		player.set("crowd_drag", minf(1.0, contact / 6.0))


# --- tiers & rendering ------------------------------------------------------

func _update_tiers() -> void:
	var n := count
	var cam := camera.global_position if camera else Vector3.ZERO
	# small hysteresis bands so zombies on a boundary don't flicker
	var near_in2 := near_radius * near_radius
	var near_out2 := (near_radius + 2.0) * (near_radius + 2.0)
	var mid_in2 := mid_radius * mid_radius
	var mid_out2 := (mid_radius + 3.0) * (mid_radius + 3.0)
	var atlas := _atlas_ready
	_near_keys.resize(0)
	var mid_n := 0
	var far_n := 0

	for i in n:
		var p := pos[i]
		var dx := p.x - cam.x
		var dz := p.y - cam.z
		var d2 := dx * dx + dz * dz
		var t := tier[i]
		if d2 < (near_out2 if t == TIER_NEAR else near_in2):
			_near_keys.append((int(d2 * 100.0) << INDEX_BITS) | i)
			continue
		var s := scale_v[i]
		if atlas and d2 < (mid_out2 if t <= TIER_MID else mid_in2):
			tier[i] = TIER_MID
			var o := mid_n * STRIDE
			_mid_buf[o] = s
			_mid_buf[o + 3] = p.x
			_mid_buf[o + 7] = ypos[i]
			_mid_buf[o + 5] = s
			_mid_buf[o + 10] = s
			_mid_buf[o + 11] = p.y
			_mid_buf[o + 12] = floorf(phase[i] * SpriteBaker.FRAMES)
			_mid_buf[o + 13] = yaw[i]
			_mid_buf[o + 14] = variant[i]
			_mid_buf[o + 15] = tint_seed[i]
			mid_n += 1
		else:
			tier[i] = TIER_FAR
			var o := far_n * STRIDE
			_far_buf[o] = s
			_far_buf[o + 3] = p.x
			_far_buf[o + 7] = ypos[i]
			_far_buf[o + 5] = s
			_far_buf[o + 10] = s
			_far_buf[o + 11] = p.y
			_far_buf[o + 12] = float(i % 97) / 97.0
			_far_buf[o + 13] = float(i % 7) / 7.0 * 0.6
			_far_buf[o + 14] = variant[i]
			_far_buf[o + 15] = tint_seed[i]
			far_n += 1

	# Closest near_cap candidates get a 3D body; the overflow becomes sprites.
	_near_keys.sort()
	var used := mini(_near_keys.size(), near_cap)
	for k in used:
		_near_stamp[_near_keys[k] & INDEX_MASK] = _frame
	# free pool slots whose zombie left the 3D range
	for slot in _slot_agent.size():
		var a := _slot_agent[slot]
		if a == -1:
			continue
		if a >= n or _near_stamp[a] != _frame:
			_slot_agent[slot] = -1
			if a < n:
				_agent_slot[a] = -1
			_near_pool[slot].visible = false
	var free_slot := 0
	for k in _near_keys.size():
		var i := _near_keys[k] & INDEX_MASK
		var p := pos[i]
		var s := scale_v[i]
		if k < used:
			tier[i] = TIER_NEAR
			var slot := _agent_slot[i]
			if slot == -1:
				while _slot_agent[free_slot] != -1:
					free_slot += 1
				slot = free_slot
				_slot_agent[slot] = i
				_agent_slot[i] = slot
				if roster and variant[i] < roster.appearance_count():
					_near_pool[slot].set_appearance(roster, variant[i])
				_near_pool[slot].set_tint_seed(tint_seed[i])
				_near_pool[slot].set_body_scale(s)
				_near_pool[slot].visible = true
			var m := _near_pool[slot]
			m.transform = Transform3D(Basis(Vector3.UP, yaw[i]), Vector3(p.x, ypos[i], p.y))
			m.set_walk_phase(phase[i])
		elif atlas:
			tier[i] = TIER_MID
			var o := mid_n * STRIDE
			_mid_buf[o] = s
			_mid_buf[o + 3] = p.x
			_mid_buf[o + 7] = ypos[i]
			_mid_buf[o + 5] = s
			_mid_buf[o + 10] = s
			_mid_buf[o + 11] = p.y
			_mid_buf[o + 12] = floorf(phase[i] * SpriteBaker.FRAMES)
			_mid_buf[o + 13] = yaw[i]
			_mid_buf[o + 14] = variant[i]
			_mid_buf[o + 15] = tint_seed[i]
			mid_n += 1
		else:
			tier[i] = TIER_FAR
			var o := far_n * STRIDE
			_far_buf[o] = s
			_far_buf[o + 3] = p.x
			_far_buf[o + 7] = ypos[i]
			_far_buf[o + 5] = s
			_far_buf[o + 10] = s
			_far_buf[o + 11] = p.y
			_far_buf[o + 12] = float(i % 97) / 97.0
			_far_buf[o + 13] = float(i % 7) / 7.0 * 0.6
			_far_buf[o + 14] = variant[i]
			_far_buf[o + 15] = tint_seed[i]
			far_n += 1

	RenderingServer.multimesh_set_buffer(_mid_mm.get_rid(), _mid_buf)
	_mid_mm.visible_instance_count = mid_n
	RenderingServer.multimesh_set_buffer(_far_mm.get_rid(), _far_buf)
	_far_mm.visible_instance_count = far_n
	stats.near = used
	stats.mid = mid_n
	stats.far = far_n


func _on_baked(result: SpriteBake) -> void:
	var albedo := result.albedo_texture() if result else null
	var normal := result.normal_texture() if result else null
	if albedo == null or normal == null:
		stats.atlas = "unavailable (only 3D zombies are drawn)"
		return
	for m in [_billboard_mat, _far_mat, _filler_mat]:
		m.set_shader_parameter("albedo_atlas", albedo)
		m.set_shader_parameter("normal_atlas", normal)
	_far_inst.visible = true
	_filler_inst.visible = true
	_atlas_ready = true
	stats.atlas = "ready"


func _build_render() -> void:
	_debug_overlay = StandardMaterial3D.new()
	_debug_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_debug_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_debug_overlay.albedo_color = Color(1.0, 0.15, 0.1, 0.6)

	_slot_agent.resize(MAX_NEAR)
	_slot_agent.fill(-1)
	for i in MAX_NEAR:
		var z := ZOMBIE_SCENE.instantiate() as Zombie
		z.visible = false
		add_child(z)
		_near_pool.append(z)

	var quad := QuadMesh.new()
	quad.size = Vector2(SpriteBaker.WORLD_W, SpriteBaker.WORLD_H)
	quad.center_offset = Vector3(0, SpriteBaker.WORLD_H * 0.5, 0)
	_billboard_mat = ShaderMaterial.new()
	_billboard_mat.shader = load("res://shaders/zombie_billboard.gdshader")
	_billboard_mat.set_shader_parameter("frames", float(SpriteBaker.FRAMES))
	_billboard_mat.set_shader_parameter("cols", float(SpriteBaker.COLS))
	_billboard_mat.set_shader_parameter("rows", float(SpriteBaker.ROWS))
	_copy_tint_params(_billboard_mat)
	_mid_mm = _make_multimesh(quad, MAX_ZOMBIES)
	_make_instance(_mid_mm, _billboard_mat)
	_mid_buf.resize(MAX_ZOMBIES * STRIDE)

	var tri := _make_triangle_mesh()
	_far_mat = ShaderMaterial.new()
	_far_mat.shader = load("res://shaders/zombie_far.gdshader")
	_far_mat.set_shader_parameter("cols", float(SpriteBaker.COLS))
	_far_mat.set_shader_parameter("rows", float(SpriteBaker.ROWS))
	_far_mat.set_shader_parameter("pose_col", float(SpriteBaker.FAR_POSE_CELL.x))
	_far_mat.set_shader_parameter("pose_row", float(SpriteBaker.FAR_POSE_CELL.y))
	_far_mat.set_shader_parameter("pose_count", float(SpriteBaker.FAR_POSES))
	_far_mat.set_shader_parameter("sprite_width", SpriteBaker.WORLD_W)
	_far_mat.set_shader_parameter("sprite_height", SpriteBaker.WORLD_H)
	_copy_tint_params(_far_mat)
	_far_mat.set_shader_parameter("grow_start", mid_radius)
	_far_mm = _make_multimesh(tri, MAX_ZOMBIES)
	_far_inst = _make_instance(_far_mm, _far_mat)
	_far_buf.resize(MAX_ZOMBIES * STRIDE)

	_filler_mat = _far_mat.duplicate() as ShaderMaterial
	_filler_mat.set_shader_parameter("drift", true)
	_filler_mat.set_shader_parameter("debug_color", Color(0.6, 0.3, 1.0))
	var filler_mm := _make_multimesh(tri, FILLER_COUNT)
	_filler_inst = _make_instance(filler_mm, _filler_mat)
	_fill_filler(filler_mm)
	# The far tiers show images from the baked atlas, so they appear once
	# the bake finishes (a second or two after start).
	_far_inst.visible = false
	_filler_inst.visible = false


## The sprites use the tint groups the importer found for the body
## material, so their colours match the 3D zombies.
func _copy_tint_params(mat: ShaderMaterial) -> void:
	var body := roster.material if roster else null
	if not body is ShaderMaterial:
		return
	for p in ["tint_ids", "tint_group_count", "tint_base", "tint_colors", "tint_color_count", "tint_variation"]:
		var v = body.get_shader_parameter(p)
		if v != null:
			mat.set_shader_parameter(p, v)


func _make_multimesh(mesh: Mesh, n: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	mm.visible_instance_count = 0
	# Fixed bounds: skips recomputing them on every buffer upload, and the
	# vertex shaders move geometry anyway.
	var big := arena_half * 4.0
	mm.custom_aabb = AABB(Vector3(-big, -5.0, -big), Vector3(big * 2.0, 20.0, big * 2.0))
	return mm


func _make_instance(mm: MultiMesh, mat: Material) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## One triangle big enough to hold a whole sprite cell: it is twice the
## cell's height, and at half its height still a little wider than the cell,
## so the zombie image fits in the bottom half.
func _make_triangle_mesh() -> ArrayMesh:
	var hw := SpriteBaker.WORLD_W * 1.05
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-hw, 0.0, 0.0), Vector3(hw, 0.0, 0.0), Vector3(0.0, 2.0 * SpriteBaker.WORLD_H, 0.0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## Decorative crowd beyond the arena, in clumps. Written once, never simulated.
func _fill_filler(mm: MultiMesh) -> void:
	var buf := PackedFloat32Array()
	buf.resize(FILLER_COUNT * STRIDE)
	var inner := arena_half * 1.5
	var outer := arena_half * 3.2
	var clumps := 60
	var placed := 0
	while placed < FILLER_COUNT:
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf_range(inner * inner, outer * outer))
		var centre := Vector2(cos(a), sin(a)) * r
		var members := mini(FILLER_COUNT / clumps + _rng.randi_range(-20, 20), FILLER_COUNT - placed)
		for m in members:
			var p := centre + Vector2(_rng.randfn(0.0, 7.0), _rng.randfn(0.0, 7.0))
			if p.length() < inner:
				p = p.normalized() * inner
			var s := _rng.randf_range(0.85, 1.15)
			var o := placed * STRIDE
			buf[o] = s
			buf[o + 3] = p.x
			buf[o + 5] = s
			buf[o + 10] = s
			buf[o + 11] = p.y
			buf[o + 12] = _rng.randf()
			buf[o + 13] = _rng.randf() * 0.6
			buf[o + 14] = roster.pick(_rng) if roster else 0
			buf[o + 15] = _rng.randf()
			placed += 1
	RenderingServer.multimesh_set_buffer(mm.get_rid(), buf)
	mm.visible_instance_count = -1
