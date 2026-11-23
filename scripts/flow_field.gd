class_name FlowField
extends RefCounted
## Grid flow field toward one target (the player).
##
## Instead of every zombie pathfinding on its own, one Dijkstra pass from the
## player's cell fills the grid with "distance to player", and each cell stores
## the downhill direction. A zombie just reads the direction under its feet,
## so the cost is the same for 50 zombies or 5,000.
##
## Terrain: bake_heights() samples the ground height of every cell from the
## physics world. Neighbouring cells only connect when the height difference
## is a climbable step (max_step), so ramps and stairs work and taller ledges
## act as walls. The sim stays 2D; zombies read their height from the grid.
##
## The field is rebuilt on a WorkerThreadPool thread whenever the player moves
## into a new cell, then swapped in when ready, so the rebuild never stalls a
## frame. Zombies follow the previous field for the few frames in between.

const UNREACHED := 0x3FFFFFFF
const ORTHO_COST := 10
const DIAG_COST := 14
## Dial's algorithm: costs per step are 10 or 14, so 15 ring buckets suffice.
const BUCKETS := 15

var cell_size: float
var origin: Vector2  ## world XZ of the corner of cell (0, 0)
var w: int
var h: int
var blocked := PackedByteArray()
## Ground height of each cell (0 until bake_heights runs).
var heights := PackedFloat32Array()
## Tallest step a zombie can walk up or down between neighbouring cells.
var max_step := 0.5
## Current direction per cell (unit vector, or zero where unreachable).
var dirs := PackedVector2Array()
var target_cell := -1
## How long the last rebuild took on the worker thread.
var last_build_ms := 0.0

var _task_id := -1
var _pending_target := -1
var _pending_dirs := PackedVector2Array()

const _NX := [1, -1, 0, 0, 1, 1, -1, -1]
const _NY := [0, 0, 1, -1, 1, -1, 1, -1]


func _init(half_extent: float, p_cell_size: float) -> void:
	cell_size = p_cell_size
	w = int(ceil(half_extent * 2.0 / cell_size))
	h = w
	origin = Vector2(-half_extent, -half_extent)
	blocked.resize(w * h)
	heights.resize(w * h)
	dirs.resize(w * h)


## Mark every cell overlapping a world-space XZ rectangle as solid.
func block_rect(r: Rect2) -> void:
	var x0 := clampi(floori((r.position.x - origin.x) / cell_size), 0, w - 1)
	var y0 := clampi(floori((r.position.y - origin.y) / cell_size), 0, h - 1)
	var x1 := clampi(floori((r.end.x - origin.x) / cell_size), 0, w - 1)
	var y1 := clampi(floori((r.end.y - origin.y) / cell_size), 0, h - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			blocked[y * w + x] = 1


## Raycast down onto every cell centre to find the ground. Cells whose
## ground is steeper than max_slope_deg are blocked. Cells with no ground
## under them keep height 0. Call when the level's collision is in place.
func bake_heights(space: PhysicsDirectSpaceState3D, top := 60.0, mask := 1, max_slope_deg := 50.0) -> void:
	finish()  # a rebuild in flight reads heights; let it end first
	var t0 := Time.get_ticks_usec()
	var min_normal_y := cos(deg_to_rad(max_slope_deg))
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = mask
	for cy in h:
		for cx in w:
			var x := origin.x + (cx + 0.5) * cell_size
			var z := origin.y + (cy + 0.5) * cell_size
			query.from = Vector3(x, top, z)
			query.to = Vector3(x, -10.0, z)
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				continue
			var c := cy * w + cx
			heights[c] = hit.position.y
			if hit.normal.y < min_normal_y:
				blocked[c] = 1
	target_cell = -1  # force a rebuild with the new heights
	print("FlowField: baked %d cell heights in %d ms" % [w * h, (Time.get_ticks_usec() - t0) / 1000])


## Height of the cell under a world position.
func height_at(p: Vector2) -> float:
	return heights[world_to_cell(p)]


## True if a zombie can't move from `from` to `to`: the target cell is
## solid, or the step between the two cells is too tall.
func move_blocked(from: Vector2, to: Vector2) -> bool:
	if is_blocked(to):
		return true
	return absf(heights[world_to_cell(to)] - heights[world_to_cell(from)]) > max_step


func world_to_cell(p: Vector2) -> int:
	var cx := clampi(int((p.x - origin.x) / cell_size), 0, w - 1)
	var cy := clampi(int((p.y - origin.y) / cell_size), 0, h - 1)
	return cy * w + cx


func is_blocked(p: Vector2) -> bool:
	var cx := floori((p.x - origin.x) / cell_size)
	var cy := floori((p.y - origin.y) / cell_size)
	if cx < 0 or cy < 0 or cx >= w or cy >= h:
		return true
	return blocked[cy * w + cx] != 0


## Smoothly interpolated direction at a world position.
func sample(p: Vector2) -> Vector2:
	var fx := (p.x - origin.x) / cell_size - 0.5
	var fy := (p.y - origin.y) / cell_size - 0.5
	var x0 := clampi(floori(fx), 0, w - 2)
	var y0 := clampi(floori(fy), 0, h - 2)
	var tx := clampf(fx - x0, 0.0, 1.0)
	var ty := clampf(fy - y0, 0.0, 1.0)
	var i0 := y0 * w + x0
	var a := dirs[i0].lerp(dirs[i0 + 1], tx)
	var b := dirs[i0 + w].lerp(dirs[i0 + w + 1], tx)
	var d := a.lerp(b, ty)
	var l := d.length()
	if l < 0.001:
		return dirs[world_to_cell(p)]
	return d / l


## Call every frame. Swaps in a finished rebuild and starts a new one when the
## target has moved to another cell.
func request_target(p: Vector2) -> void:
	if _task_id != -1:
		if not WorkerThreadPool.is_task_completed(_task_id):
			return
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
		dirs = _pending_dirs
		target_cell = _pending_target
	var c := world_to_cell(p)
	if c != target_cell:
		_pending_target = c
		_task_id = WorkerThreadPool.add_task(_build.bind(c), false, "flow field")


## Block until any rebuild in flight is done (used on shutdown and in tests).
func finish() -> void:
	if _task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
		dirs = _pending_dirs
		target_cell = _pending_target


func _build(target: int) -> void:
	var t0 := Time.get_ticks_usec()
	var n := w * h
	var cost := PackedInt32Array()
	cost.resize(n)
	cost.fill(UNREACHED)
	# One flat ring of buckets: bucket b occupies [b * n, b * n + len[b]).
	var ring := PackedInt32Array()
	ring.resize(BUCKETS * n)
	var lens := PackedInt32Array()
	lens.resize(BUCKETS)

	cost[target] = 0
	ring[0] = target
	lens[0] = 1
	var pending := 1
	var cur := 0
	while pending > 0:
		var b := cur % BUCKETS
		var base := b * n
		var k := 0
		while k < lens[b]:
			var c := ring[base + k]
			k += 1
			if cost[c] != cur:
				continue  # stale entry, already settled cheaper
			var cx := c % w
			var cy := c / w
			for dir_i in 8:
				var nx: int = cx + _NX[dir_i]
				var ny: int = cy + _NY[dir_i]
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var nc := ny * w + nx
				if blocked[nc] != 0 or absf(heights[nc] - heights[c]) > max_step:
					continue
				var step := ORTHO_COST
				if dir_i >= 4:
					# no cutting diagonally past a wall corner
					if blocked[cy * w + nx] != 0 or blocked[ny * w + cx] != 0:
						continue
					step = DIAG_COST
				var new_cost := cur + step
				if new_cost < cost[nc]:
					cost[nc] = new_cost
					var nb := new_cost % BUCKETS
					ring[nb * n + lens[nb]] = nc
					lens[nb] += 1
					pending += 1
		pending -= lens[b]
		lens[b] = 0
		cur += 1

	# Direction = weighted sum of downhill neighbours, which gives smooth
	# headings instead of only eight compass directions.
	var out := PackedVector2Array()
	out.resize(n)
	var inv_diag := 1.0 / sqrt(2.0)
	for c in n:
		var here := cost[c]
		var cx := c % w
		var cy := c / w
		var d := Vector2.ZERO
		for dir_i in 8:
			var nx: int = cx + _NX[dir_i]
			var ny: int = cy + _NY[dir_i]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var nc := ny * w + nx
			var other := cost[nc]
			if other >= here:
				continue
			# don't point down a ledge the zombie can't step off
			if here != UNREACHED and absf(heights[nc] - heights[c]) > max_step:
				continue
			# Blocked cells are UNREACHED, so they never pull; a blocked cell
			# itself (here == UNREACHED) points out toward open ground.
			var drop := float(mini(here - other, 40))
			var unit := Vector2(_NX[dir_i], _NY[dir_i])
			if dir_i >= 4:
				unit *= inv_diag
			d += unit * drop
		out[c] = d.normalized() if d.length_squared() > 0.0 else Vector2.ZERO
	_pending_dirs = out
	last_build_ms = (Time.get_ticks_usec() - t0) / 1000.0
