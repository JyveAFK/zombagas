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
## is a climbable step (fltMaxStep), so ramps and stairs work and taller ledges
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

var fltCellSize: float
var vc2Origin: Vector2  ## world XZ of the corner of cell (0, 0)
var intWidth: int
var intHeight: int
var intBlockedArray := PackedByteArray()
## Ground height of each cell (0 until bake_heights runs).
var fltHeightArray := PackedFloat32Array()
## Ground normal of each cell (straight up until bake_heights runs, and on
## anything steeper than 60 degrees), for laying blob shadows on ramps.
var vc3NormalArray := PackedVector3Array()
## Tallest step a zombie can walk up or down between neighbouring cells.
var fltMaxStep := 0.5
## Current direction per cell (unit vector, or zero where unreachable).
var vc2DirArray := PackedVector2Array()
var intTargetCell := -1
## How long the last rebuild took on the worker thread.
var fltLastBuildMs := 0.0

var _intTaskId := -1
var _intPendingTarget := -1
var _vc2PendingDirArray := PackedVector2Array()

const _NX := [1, -1, 0, 0, 1, 1, -1, -1]
const _NY := [0, 0, 1, -1, 1, -1, 1, -1]


func _init(fltHalfExtent: float, fltCellSizeIn: float) -> void:
	fltCellSize = fltCellSizeIn
	intWidth = int(ceil(fltHalfExtent * 2.0 / fltCellSize))
	intHeight = intWidth
	vc2Origin = Vector2(-fltHalfExtent, -fltHalfExtent)
	intBlockedArray.resize(intWidth * intHeight)
	fltHeightArray.resize(intWidth * intHeight)
	vc3NormalArray.resize(intWidth * intHeight)
	vc3NormalArray.fill(Vector3.UP)
	vc2DirArray.resize(intWidth * intHeight)


## Mark every cell overlapping a world-space XZ rectangle as solid.
func block_rect(objRect: Rect2) -> void:
	var intX0 := clampi(floori((objRect.position.x - vc2Origin.x) / fltCellSize), 0, intWidth - 1)
	var intY0 := clampi(floori((objRect.position.y - vc2Origin.y) / fltCellSize), 0, intHeight - 1)
	var intX1 := clampi(floori((objRect.end.x - vc2Origin.x) / fltCellSize), 0, intWidth - 1)
	var intY1 := clampi(floori((objRect.end.y - vc2Origin.y) / fltCellSize), 0, intHeight - 1)
	for intY in range(intY0, intY1 + 1):
		for intX in range(intX0, intX1 + 1):
			intBlockedArray[intY * intWidth + intX] = 1


## Raycast down onto every cell centre to find the ground. Cells whose
## ground is steeper than max_slope_deg are blocked. Cells with no ground
## under them keep height 0. Call when the level's collision is in place.
func bake_heights(objSpace: PhysicsDirectSpaceState3D, fltTop := 60.0, intMask := 1, fltMaxSlopeDeg := 50.0) -> void:
	finish()  # a rebuild in flight reads heights; let it end first
	var intStartUsec := Time.get_ticks_usec()
	var fltMinNormalY := cos(deg_to_rad(fltMaxSlopeDeg))
	var objQuery := PhysicsRayQueryParameters3D.new()
	objQuery.collision_mask = intMask
	for intCellY in intHeight:
		for intCellX in intWidth:
			var fltX := vc2Origin.x + (intCellX + 0.5) * fltCellSize
			var fltZ := vc2Origin.y + (intCellY + 0.5) * fltCellSize
			objQuery.from = Vector3(fltX, fltTop, fltZ)
			objQuery.to = Vector3(fltX, -10.0, fltZ)
			var dicHit := objSpace.intersect_ray(objQuery)
			if dicHit.is_empty():
				continue
			var intCell := intCellY * intWidth + intCellX
			fltHeightArray[intCell] = dicHit.position.y
			vc3NormalArray[intCell] = dicHit.normal if dicHit.normal.y > 0.5 else Vector3.UP
			if dicHit.normal.y < fltMinNormalY:
				intBlockedArray[intCell] = 1
	intTargetCell = -1  # force a rebuild with the new heights
	print("FlowField: baked %d cell heights in %d ms" % [intWidth * intHeight, roundi((Time.get_ticks_usec() - intStartUsec) / 1000.0)])


## The ground grid as a texture for shaders (blob shadows): one texel per
## cell, red = height, green and blue = the ground normal's x and z.
func ground_texture() -> ImageTexture:
	var fltDataArray := PackedFloat32Array()
	fltDataArray.resize(intWidth * intHeight * 3)
	for intCell in intWidth * intHeight:
		fltDataArray[intCell * 3] = fltHeightArray[intCell]
		fltDataArray[intCell * 3 + 1] = vc3NormalArray[intCell].x
		fltDataArray[intCell * 3 + 2] = vc3NormalArray[intCell].z
	var resImage := Image.create_from_data(intWidth, intHeight, false, Image.FORMAT_RGBF, fltDataArray.to_byte_array())
	return ImageTexture.create_from_image(resImage)


## Height of the cell under a world position.
func height_at(vc2Pos: Vector2) -> float:
	return fltHeightArray[world_to_cell(vc2Pos)]


## True if a zombie can't move from `from` to `to`: the target cell is
## solid, or the step between the two cells is too tall.
func move_blocked(vc2From: Vector2, vc2To: Vector2) -> bool:
	if is_blocked(vc2To):
		return true
	return absf(fltHeightArray[world_to_cell(vc2To)] - fltHeightArray[world_to_cell(vc2From)]) > fltMaxStep


func world_to_cell(vc2Pos: Vector2) -> int:
	var intCellX := clampi(int((vc2Pos.x - vc2Origin.x) / fltCellSize), 0, intWidth - 1)
	var intCellY := clampi(int((vc2Pos.y - vc2Origin.y) / fltCellSize), 0, intHeight - 1)
	return intCellY * intWidth + intCellX


func is_blocked(vc2Pos: Vector2) -> bool:
	var intCellX := floori((vc2Pos.x - vc2Origin.x) / fltCellSize)
	var intCellY := floori((vc2Pos.y - vc2Origin.y) / fltCellSize)
	if intCellX < 0 or intCellY < 0 or intCellX >= intWidth or intCellY >= intHeight:
		return true
	return intBlockedArray[intCellY * intWidth + intCellX] != 0


## Smoothly interpolated direction at a world position.
func sample(vc2Pos: Vector2) -> Vector2:
	var fltCellX := (vc2Pos.x - vc2Origin.x) / fltCellSize - 0.5
	var fltCellY := (vc2Pos.y - vc2Origin.y) / fltCellSize - 0.5
	var intX0 := clampi(floori(fltCellX), 0, intWidth - 2)
	var intY0 := clampi(floori(fltCellY), 0, intHeight - 2)
	var fltTx := clampf(fltCellX - intX0, 0.0, 1.0)
	var fltTy := clampf(fltCellY - intY0, 0.0, 1.0)
	var intCell0 := intY0 * intWidth + intX0
	var vc2Top := vc2DirArray[intCell0].lerp(vc2DirArray[intCell0 + 1], fltTx)
	var vc2Bottom := vc2DirArray[intCell0 + intWidth].lerp(vc2DirArray[intCell0 + intWidth + 1], fltTx)
	var vc2Dir := vc2Top.lerp(vc2Bottom, fltTy)
	var fltLength := vc2Dir.length()
	if fltLength < 0.001:
		return vc2DirArray[world_to_cell(vc2Pos)]
	return vc2Dir / fltLength


## Call every frame. Swaps in a finished rebuild and starts a new one when the
## target has moved to another cell.
func request_target(vc2Pos: Vector2) -> void:
	if _intTaskId != -1:
		if not WorkerThreadPool.is_task_completed(_intTaskId):
			return
		WorkerThreadPool.wait_for_task_completion(_intTaskId)
		_intTaskId = -1
		vc2DirArray = _vc2PendingDirArray
		intTargetCell = _intPendingTarget
	var intCell := world_to_cell(vc2Pos)
	if intCell != intTargetCell:
		_intPendingTarget = intCell
		_intTaskId = WorkerThreadPool.add_task(_build.bind(intCell), false, "flow field")


## Block until any rebuild in flight is done (used on shutdown and in tests).
func finish() -> void:
	if _intTaskId != -1:
		WorkerThreadPool.wait_for_task_completion(_intTaskId)
		_intTaskId = -1
		vc2DirArray = _vc2PendingDirArray
		intTargetCell = _intPendingTarget


func _build(intTarget: int) -> void:
	var intStartUsec := Time.get_ticks_usec()
	var intCellCount := intWidth * intHeight
	var intCostArray := PackedInt32Array()
	intCostArray.resize(intCellCount)
	intCostArray.fill(UNREACHED)
	# One flat ring of buckets: bucket b occupies [b * n, b * n + len[b]).
	var intRingArray := PackedInt32Array()
	intRingArray.resize(BUCKETS * intCellCount)
	var intLenArray := PackedInt32Array()
	intLenArray.resize(BUCKETS)

	intCostArray[intTarget] = 0
	intRingArray[0] = intTarget
	intLenArray[0] = 1
	var intPending := 1
	var intCur := 0
	while intPending > 0:
		var intBucket := intCur % BUCKETS
		var intBase := intBucket * intCellCount
		var intEntry := 0
		while intEntry < intLenArray[intBucket]:
			var intCell := intRingArray[intBase + intEntry]
			intEntry += 1
			if intCostArray[intCell] != intCur:
				continue  # stale entry, already settled cheaper
			var intCellX := intCell % intWidth
			# exact: doubles divide whole numbers this small without error
			var intCellY := floori(float(intCell) / intWidth)
			for intDir in 8:
				var intNeighbourX: int = intCellX + _NX[intDir]
				var intNeighbourY: int = intCellY + _NY[intDir]
				if intNeighbourX < 0 or intNeighbourY < 0 or intNeighbourX >= intWidth or intNeighbourY >= intHeight:
					continue
				var intNeighbour := intNeighbourY * intWidth + intNeighbourX
				if intBlockedArray[intNeighbour] != 0 or absf(fltHeightArray[intNeighbour] - fltHeightArray[intCell]) > fltMaxStep:
					continue
				var intStep := ORTHO_COST
				if intDir >= 4:
					# no cutting diagonally past a wall corner
					if intBlockedArray[intCellY * intWidth + intNeighbourX] != 0 or intBlockedArray[intNeighbourY * intWidth + intCellX] != 0:
						continue
					intStep = DIAG_COST
				var intNewCost := intCur + intStep
				if intNewCost < intCostArray[intNeighbour]:
					intCostArray[intNeighbour] = intNewCost
					var intNewBucket := intNewCost % BUCKETS
					intRingArray[intNewBucket * intCellCount + intLenArray[intNewBucket]] = intNeighbour
					intLenArray[intNewBucket] += 1
					intPending += 1
		intPending -= intLenArray[intBucket]
		intLenArray[intBucket] = 0
		intCur += 1

	# Direction = weighted sum of downhill neighbours, which gives smooth
	# headings instead of only eight compass directions.
	var vc2OutArray := PackedVector2Array()
	vc2OutArray.resize(intCellCount)
	var fltInvDiag := 1.0 / sqrt(2.0)
	for intCell in intCellCount:
		var intHere := intCostArray[intCell]
		var intCellX := intCell % intWidth
		var intCellY := floori(float(intCell) / intWidth)
		var vc2Dir := Vector2.ZERO
		for intDir in 8:
			var intNeighbourX: int = intCellX + _NX[intDir]
			var intNeighbourY: int = intCellY + _NY[intDir]
			if intNeighbourX < 0 or intNeighbourY < 0 or intNeighbourX >= intWidth or intNeighbourY >= intHeight:
				continue
			var intNeighbour := intNeighbourY * intWidth + intNeighbourX
			var intOther := intCostArray[intNeighbour]
			if intOther >= intHere:
				continue
			# don't point down a ledge the zombie can't step off
			if intHere != UNREACHED and absf(fltHeightArray[intNeighbour] - fltHeightArray[intCell]) > fltMaxStep:
				continue
			# Blocked cells are UNREACHED, so they never pull; a blocked cell
			# itself (here == UNREACHED) points out toward open ground.
			var fltDrop := float(mini(intHere - intOther, 40))
			var vc2Unit := Vector2(_NX[intDir], _NY[intDir])
			if intDir >= 4:
				vc2Unit *= fltInvDiag
			vc2Dir += vc2Unit * fltDrop
		vc2OutArray[intCell] = vc2Dir.normalized() if vc2Dir.length_squared() > 0.0 else Vector2.ZERO
	_vc2PendingDirArray = vc2OutArray
	fltLastBuildMs = (Time.get_ticks_usec() - intStartUsec) / 1000.0
