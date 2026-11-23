class_name PlayerImporter
extends RefCounted
## Turns the player model in res://player/models/ into res://player/player_model.tscn:
##
##   Model (Node3D, turned to face -Z; imported humanoids face +Z)
##     Skeleton (Skeleton3D, the shared Synty-style rig)
##       Body (MeshInstance3D, skinned to it)
##
## player.tscn instances that scene, so re-running this never touches the
## player's camera, collision or tuning. Run it whenever the model changes:
##   godot --headless --path . -s res://tools/import_player_cli.gd
##
## Two kinds of model work:
##   - Rigged (the FBX has a Skeleton3D with skinned meshes): the skeleton and
##     meshes are used as they are, with any import scale (Blender's x100)
##     baked in. Mixamo bone names work too (see PlayerPose).
##   - Unrigged modular Synty parts (static meshes named like
##     SK_HUMN_BASE_01_13ALWL_HU01_039, where ALWL = lower arm left): the
##     parts are merged into one mesh and skinned automatically to the
##     zombie rig, with the rig's elbows, wrists, knees and ankles moved to
##     where this model's parts meet. Each vertex is weighted to the one or
##     two closest bones its part is allowed to follow (see PART_BONES).
## Materials: set them up in the editor on player_model.tscn's meshes (or
## on the player in player.tscn); a re-import keeps any material a mesh of
## the same name already had. New meshes get the FBX's own material, or a
## plain stand-in (the Synty atlas from res://player/textures/ if one is there).

const MODELS_DIR := "res://player/models"
const TEXTURES_DIR := "res://player/textures"
const OUTPUT_DIR := "res://player/model"
const MODEL_SCENE_PATH := "res://player/player_model.tscn"
const MESH_PATH := "res://player/model/player_mesh.res"
const SKIN_PATH := "res://player/model/player_skin.res"
const MATERIAL_PATH := "res://player/model/player_material.tres"
const FALLBACK_RIG := "res://zombies/models/SK_Zombie_Biker_Male_01.fbx"
## Which bones each modular part may follow. The part code is the four
## letters after the two-digit number in the part's name.
const PART_BONES := {
	"HAIR": ["head"], "HEAD": ["head", "neck_01"], "EYEL": ["head"], "EYER": ["head"],
	"EBRL": ["head"], "EBRR": ["head"], "EARL": ["head"], "EARR": ["head"],
	"TETH": ["head"], "NOSE": ["head"], "AFAC": ["head"], "AHED": ["head"],
	"TORS": ["Pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "clavicle_l", "clavicle_r"],
	"AUPL": ["UpperArm_L", "clavicle_l", "lowerarm_l"], "AUPR": ["UpperArm_R", "clavicle_r", "lowerarm_r"],
	"ALWL": ["lowerarm_l", "UpperArm_L", "Hand_L"], "ALWR": ["lowerarm_r", "UpperArm_R", "Hand_R"],
	"HNDL": ["Hand_L"], "HNDR": ["Hand_R"],
	"HIPS": ["Pelvis", "spine_01", "Thigh_L", "Thigh_R", "calf_l", "calf_r"],
	"LEGL": ["calf_l", "Thigh_L", "Foot_L"], "LEGR": ["calf_r", "Thigh_R", "Foot_R"],
	"FOTL": ["Foot_L", "ball_l", "calf_l"], "FOTR": ["Foot_R", "ball_r", "calf_r"],
}
## Joints moved to where two parts meet: bone -> [parent part, child part].
const JOINT_FITS := {
	"lowerarm_l": ["AUPL", "ALWL"], "lowerarm_r": ["AUPR", "ALWR"],
	"Hand_L": ["ALWL", "HNDL"], "Hand_R": ["ALWR", "HNDR"],
	"calf_l": ["HIPS", "LEGL"], "calf_r": ["HIPS", "LEGR"],
	"Foot_L": ["LEGL", "FOTL"], "Foot_R": ["LEGR", "FOTR"],
}
## Used where a part has no other bone to follow, e.g. a part code that
## isn't in PART_BONES.
const DEFAULT_BONES := ["spine_02"]


## Materials set in the editor on the current player_model.tscn meshes,
## by mesh name. Re-importing puts them back, so material setup done in
## the engine survives a model update.
static var _dicKeptMaterials := {}


static func _existing_materials() -> Dictionary:
	var dicOut := {}
	if not ResourceLoader.exists(MODEL_SCENE_PATH):
		return dicOut
	var resOld := ResourceLoader.load(MODEL_SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if resOld == null:
		return dicOut
	var nodOld := resOld.instantiate()
	for nodNode in nodOld.find_children("*", "MeshInstance3D", true, false):
		var nodMesh := nodNode as MeshInstance3D
		var objSurfaceArray := []
		for intSurface in nodMesh.get_surface_override_material_count():
			objSurfaceArray.append(nodMesh.get_surface_override_material(intSurface))
		dicOut[String(nodMesh.name)] = {"override": nodMesh.material_override, "surfaces": objSurfaceArray}
	nodOld.free()
	return dicOut


## Give a new mesh node the materials its namesake had, if any; returns
## whether it had some.
static func _restore_materials(nodBody: MeshInstance3D) -> bool:
	var dicKept: Dictionary = _dicKeptMaterials.get(String(nodBody.name), {})
	if dicKept.is_empty():
		return false
	nodBody.material_override = dicKept.override
	var objSurfaceArray: Array = dicKept.surfaces
	for intSurface in mini(objSurfaceArray.size(), nodBody.get_surface_override_material_count()):
		nodBody.set_surface_override_material(intSurface, objSurfaceArray[intSurface])
	return true


static func model_path() -> String:
	if DirAccess.dir_exists_absolute(MODELS_DIR):
		for strFile in DirAccess.get_files_at(MODELS_DIR):
			if strFile.get_extension().to_lower() in ["fbx", "glb", "gltf", "blend"]:
				return MODELS_DIR.path_join(strFile)
	return ""


static func texture_path() -> String:
	if DirAccess.dir_exists_absolute(TEXTURES_DIR):
		var strFileArray := Array(DirAccess.get_files_at(TEXTURES_DIR))
		strFileArray.sort()
		for strFile in strFileArray:
			if String(strFile).get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "tga"]:
				return TEXTURES_DIR.path_join(strFile)
	return ""


## Returns a short report.
static func import_player() -> String:
	var strPath := model_path()
	if strPath == "":
		return "no player model in " + MODELS_DIR
	var resPacked := load(strPath) as PackedScene
	if resPacked == null:
		return "could not load " + strPath
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIR)
	_dicKeptMaterials = _existing_materials()
	var nodRoot := resPacked.instantiate()
	var nodSkeletonArray := nodRoot.find_children("*", "Skeleton3D", true, false)
	var strReport := ""
	var nodModel: Node3D
	if not nodSkeletonArray.is_empty():
		nodModel = _from_rigged(nodSkeletonArray[0] as Skeleton3D)
		strReport = "%s: rigged model, skeleton used as is" % strPath.get_file()
	else:
		var dicResult := _from_parts(nodRoot)
		nodModel = dicResult.model
		strReport = "%s: %s" % [strPath.get_file(), dicResult.report]
	nodRoot.free()
	if nodModel == null:
		return strReport
	var resPackedOut := PackedScene.new()
	var intError := resPackedOut.pack(nodModel)
	if intError == OK:
		intError = ResourceSaver.save(resPackedOut, MODEL_SCENE_PATH)
	nodModel.free()
	return "%s\n-> %s: %s" % [strReport, MODEL_SCENE_PATH, error_string(intError)]


static func _material(resOriginal: Material) -> Material:
	var resMaterial: StandardMaterial3D
	if ResourceLoader.exists(MATERIAL_PATH):
		resMaterial = load(MATERIAL_PATH) as StandardMaterial3D
	if resMaterial == null:
		resMaterial = StandardMaterial3D.new()
		resMaterial.roughness = 0.85
	var strTexture := texture_path()
	if strTexture != "":
		resMaterial.albedo_texture = load(strTexture)
		resMaterial.albedo_color = Color.WHITE
	elif resOriginal is StandardMaterial3D and (resOriginal as StandardMaterial3D).albedo_texture:
		resMaterial.albedo_texture = (resOriginal as StandardMaterial3D).albedo_texture
	else:
		# no texture yet: a plain colour so the shape reads
		resMaterial.albedo_texture = null
		resMaterial.albedo_color = Color(0.32, 0.3, 0.36)
	ResourceSaver.save(resMaterial, MATERIAL_PATH)
	return load(MATERIAL_PATH)


static func _new_model_root() -> Node3D:
	var nodModel := Node3D.new()
	nodModel.name = "Model"
	nodModel.rotation.y = PI  # the models face +Z; the player moves along -Z
	return nodModel


static func _add(nodParent: Node, nodChild: Node, nodOwner: Node) -> void:
	nodParent.add_child(nodChild)
	nodChild.owner = nodOwner


static func _copy_skeleton(nodSource: Skeleton3D) -> Skeleton3D:
	var nodSkeleton := Skeleton3D.new()
	nodSkeleton.name = "Skeleton"
	for intBone in nodSource.get_bone_count():
		nodSkeleton.add_bone(nodSource.get_bone_name(intBone))
	for intBone in nodSource.get_bone_count():
		nodSkeleton.set_bone_parent(intBone, nodSource.get_bone_parent(intBone))
		nodSkeleton.set_bone_rest(intBone, nodSource.get_bone_rest(intBone))
		nodSkeleton.set_bone_pose(intBone, nodSource.get_bone_rest(intBone))
	return nodSkeleton


# --- rigged model ----------------------------------------------------------------

static func _from_rigged(nodSource: Skeleton3D) -> Node3D:
	# Blender FBX exports usually put the armature under a node scaled by
	# 100 (centimetres). Bake that into the skeleton, meshes and skin so the
	# model is in metres with no scaled nodes: the player's poses, crouch and
	# bat placement all work in metres.
	var trnBake := _transform_to(nodSource, nodSource.owner if nodSource.owner else nodSource)
	var nodModel := _new_model_root()
	var nodSkeleton := _copy_skeleton(nodSource)
	var intBoneCount := nodSkeleton.get_bone_count()
	var trnGlobalArray: Array[Transform3D] = []
	trnGlobalArray.resize(intBoneCount)
	for intBone in intBoneCount:
		var trnRest := nodSource.get_bone_global_rest(intBone)
		var trnBaked := trnBake * trnRest
		trnGlobalArray[intBone] = Transform3D(trnBaked.basis.orthonormalized(), trnBaked.origin)
	for intBone in intBoneCount:
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var trnLocal := trnGlobalArray[intBone] if intParent == -1 else trnGlobalArray[intParent].affine_inverse() * trnGlobalArray[intBone]
		nodSkeleton.set_bone_rest(intBone, trnLocal)
		nodSkeleton.set_bone_pose(intBone, trnLocal)
	_add(nodModel, nodSkeleton, nodModel)
	var fltScale := trnBake.basis.get_scale().x
	var trnUnscale := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * fltScale), Vector3.ZERO)
	var intPart := 0
	for nodNode in nodSource.find_children("*", "MeshInstance3D", true, false):
		var nodSourceMesh := nodNode as MeshInstance3D
		if nodSourceMesh.mesh == null:
			continue
		var nodBody := MeshInstance3D.new()
		# named after the source mesh so materials set on it survive a re-import
		nodBody.name = nodSourceMesh.name
		var trnMesh := trnBake * _transform_below(nodSourceMesh, nodSource)
		nodBody.mesh = _save(_baked_mesh(nodSourceMesh.mesh, trnMesh), OUTPUT_DIR.path_join("player_mesh_%d.res" % intPart))
		if nodSourceMesh.skin:
			var resSkin := nodSourceMesh.skin.duplicate(true) as Skin
			# a bind maps mesh space to bone space; both are now baked
			for intBind in resSkin.get_bind_count():
				resSkin.set_bind_pose(intBind, trnUnscale * resSkin.get_bind_pose(intBind) * trnMesh.affine_inverse())
			nodBody.skin = _save(resSkin, OUTPUT_DIR.path_join("player_skin_%d.res" % intPart))
		_add(nodSkeleton, nodBody, nodModel)
		if not _restore_materials(nodBody):
			var resOverride := _rigged_material(nodSourceMesh.mesh.surface_get_material(0))
			if resOverride:
				nodBody.material_override = resOverride
		nodBody.skeleton = NodePath("..")
		intPart += 1
	return nodModel


## Meshes keep the FBX's own materials when it found their textures (put
## the textures next to the FBX in player/models/). Otherwise the Synty atlas
## material ("Apoc...") uses the first image in player/textures/, and any
## other material gets a plain stand-in colour so the shape still reads.
static func _rigged_material(resOriginal: Material) -> Material:
	if resOriginal is StandardMaterial3D and (resOriginal as StandardMaterial3D).albedo_texture:
		return null
	var strName := resOriginal.resource_name if resOriginal else ""
	if strName.to_lower().begins_with("apoc") or strName == "":
		return _material(resOriginal)
	var strPath := OUTPUT_DIR.path_join("player_%s.tres" % strName.to_snake_case().replace(".", "_"))
	var resMaterial: StandardMaterial3D
	if ResourceLoader.exists(strPath):
		resMaterial = load(strPath) as StandardMaterial3D
	if resMaterial == null:
		resMaterial = StandardMaterial3D.new()
		resMaterial.roughness = 0.8
		resMaterial.albedo_color = Color(0.12, 0.11, 0.12) if strName.to_lower().contains("hair") else Color(0.2, 0.22, 0.25)
		ResourceSaver.save(resMaterial, strPath)
	return load(strPath)


## A copy of resSource with every vertex moved by trnBake (normals turned).
static func _baked_mesh(resSource: Mesh, trnBake: Transform3D) -> Mesh:
	if trnBake.is_equal_approx(Transform3D.IDENTITY):
		return resSource.duplicate(true)
	var resOut := ArrayMesh.new()
	var trnNormal := trnBake.basis.orthonormalized()
	for intSurface in resSource.get_surface_count():
		var objArrays := resSource.surface_get_arrays(intSurface)
		var vc3VertexArray: PackedVector3Array = objArrays[Mesh.ARRAY_VERTEX]
		for intIndex in vc3VertexArray.size():
			vc3VertexArray[intIndex] = trnBake * vc3VertexArray[intIndex]
		objArrays[Mesh.ARRAY_VERTEX] = vc3VertexArray
		if objArrays[Mesh.ARRAY_NORMAL] != null:
			var vc3NormalArray: PackedVector3Array = objArrays[Mesh.ARRAY_NORMAL]
			for intIndex in vc3NormalArray.size():
				vc3NormalArray[intIndex] = (trnNormal * vc3NormalArray[intIndex]).normalized()
			objArrays[Mesh.ARRAY_NORMAL] = vc3NormalArray
		objArrays[Mesh.ARRAY_TANGENT] = null  # stale after the move; no normal maps on the player yet
		var intFlags: int = resSource.surface_get_format(intSurface) & ~Mesh.ARRAY_FORMAT_TANGENT
		intFlags &= ~((1 << Mesh.ARRAY_MAX) - 1)  # keep only the flag bits
		resOut.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, objArrays, [], {}, intFlags)
		resOut.surface_set_material(intSurface, resSource.surface_get_material(intSurface))
	return resOut


static func _save(resResource: Resource, strPath: String) -> Resource:
	ResourceSaver.save(resResource, strPath)
	return load(strPath)


# --- unrigged modular parts ------------------------------------------------------

static func _part_code(strName: String) -> String:
	var objRegex := RegEx.new()
	objRegex.compile("_\\d\\d([A-Z]{4})_")
	var objMatch := objRegex.search(strName)
	return objMatch.get_string(1) if objMatch else ""


static func _from_parts(nodRoot: Node) -> Dictionary:
	var resRig := load(FALLBACK_RIG) as PackedScene
	if resRig == null:
		return {"model": null, "report": "unrigged, and no rig to bind it to (%s)" % FALLBACK_RIG}
	var nodRigRoot := resRig.instantiate()
	var nodRig := nodRigRoot.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

	# Gather every part's vertices in the model's own space.
	var dicPartArray: Array[Dictionary] = []
	var objBounds := AABB()
	var bolFirst := true
	var resOriginalMaterial: Material
	for nodNode in nodRoot.find_children("*", "MeshInstance3D", true, false):
		var nodPart := nodNode as MeshInstance3D
		if nodPart.mesh == null:
			continue
		var trnPart := _transform_to(nodPart, nodRoot)
		for intSurface in nodPart.mesh.get_surface_count():
			var objArrays := nodPart.mesh.surface_get_arrays(intSurface)
			var vc3VertexArray: PackedVector3Array = objArrays[Mesh.ARRAY_VERTEX]
			var vc3NormalArray: PackedVector3Array = objArrays[Mesh.ARRAY_NORMAL] if objArrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			for intIndex in vc3VertexArray.size():
				vc3VertexArray[intIndex] = trnPart * vc3VertexArray[intIndex]
			for intIndex in vc3NormalArray.size():
				vc3NormalArray[intIndex] = (trnPart.basis * vc3NormalArray[intIndex]).normalized()
			if resOriginalMaterial == null:
				resOriginalMaterial = nodPart.mesh.surface_get_material(intSurface)
			var objPartBounds := AABB(vc3VertexArray[0], Vector3.ZERO)
			for vc3Vertex in vc3VertexArray:
				objPartBounds = objPartBounds.expand(vc3Vertex)
			objBounds = objPartBounds if bolFirst else objBounds.merge(objPartBounds)
			bolFirst = false
			dicPartArray.append({
				"code": _part_code(nodPart.name), "vertices": vc3VertexArray, "normals": vc3NormalArray,
				"uvs": objArrays[Mesh.ARRAY_TEX_UV], "indices": objArrays[Mesh.ARRAY_INDEX], "bounds": objPartBounds,
			})
	if dicPartArray.is_empty():
		nodRigRoot.free()
		return {"model": null, "report": "no meshes found"}

	# Centre the model on the origin in X/Z, like the rig.
	# Stays at its own height: Synty models already stand on y = 0.
	var vc3Shift := Vector3(-objBounds.get_center().x, 0.0, -objBounds.get_center().z)
	var dicBoundsByCode := {}
	for dicPart in dicPartArray:
		var vc3VertexArray: PackedVector3Array = dicPart.vertices
		for intIndex in vc3VertexArray.size():
			vc3VertexArray[intIndex] += vc3Shift
		dicPart.vertices = vc3VertexArray
		var objPartBounds: AABB = dicPart.bounds
		dicPart.bounds = AABB(objPartBounds.position + vc3Shift, objPartBounds.size)
		if dicBoundsByCode.has(dicPart.code):
			dicBoundsByCode[dicPart.code] = (dicBoundsByCode[dicPart.code] as AABB).merge(dicPart.bounds)
		else:
			dicBoundsByCode[dicPart.code] = dicPart.bounds

	# Fit the rig: global rest of every bone, with the joints moved to where
	# this model's parts meet. Children follow their moved parent.
	var nodSkeleton := _copy_skeleton(nodRig)
	var intBoneCount := nodSkeleton.get_bone_count()
	var trnGlobalArray: Array[Transform3D] = []
	trnGlobalArray.resize(intBoneCount)
	var intOrderArray := _parents_first(nodSkeleton)
	var vc3MoveArray := PackedVector3Array()
	vc3MoveArray.resize(intBoneCount)
	var strFitArray := PackedStringArray()
	for intBone in intOrderArray:
		var trnGlobal := nodRig.get_bone_global_rest(intBone)
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var vc3Move := vc3MoveArray[intParent] if intParent != -1 else Vector3.ZERO
		var strName := nodSkeleton.get_bone_name(intBone)
		if JOINT_FITS.has(strName):
			var strPairArray: Array = JOINT_FITS[strName]
			if dicBoundsByCode.has(strPairArray[0]) and dicBoundsByCode.has(strPairArray[1]):
				var objOverlap := (dicBoundsByCode[strPairArray[0]] as AABB).intersection(dicBoundsByCode[strPairArray[1]])
				if objOverlap.has_volume() or objOverlap.size != Vector3.ZERO:
					var vc3Target := objOverlap.get_center()
					vc3Move = vc3Target - trnGlobal.origin
					strFitArray.append(strName)
		vc3MoveArray[intBone] = vc3Move
		trnGlobal.origin += vc3Move
		trnGlobalArray[intBone] = trnGlobal
	for intBone in intBoneCount:
		var intParent := nodSkeleton.get_bone_parent(intBone)
		var trnLocal := trnGlobalArray[intBone] if intParent == -1 else trnGlobalArray[intParent].affine_inverse() * trnGlobalArray[intBone]
		nodSkeleton.set_bone_rest(intBone, trnLocal)
		nodSkeleton.set_bone_pose(intBone, trnLocal)

	# Bone segments (head -> first child's head) for weighting.
	var vc3HeadArray := PackedVector3Array()
	var vc3TailArray := PackedVector3Array()
	vc3HeadArray.resize(intBoneCount)
	vc3TailArray.resize(intBoneCount)
	for intBone in intBoneCount:
		vc3HeadArray[intBone] = trnGlobalArray[intBone].origin
		var intChildArray := nodSkeleton.get_bone_children(intBone)
		var vc3Tail := trnGlobalArray[intBone].origin + trnGlobalArray[intBone].basis.y.normalized() * 0.08
		for intChild in intChildArray:
			# the main child: the one furthest away (e.g. the middle finger over the thumb)
			if trnGlobalArray[intChild].origin.distance_to(vc3HeadArray[intBone]) > vc3Tail.distance_to(vc3HeadArray[intBone]) or intChildArray.size() == 1:
				vc3Tail = trnGlobalArray[intChild].origin
		vc3TailArray[intBone] = vc3Tail

	# Merge into one skinned surface.
	var vc3AllVertexArray := PackedVector3Array()
	var vc3AllNormalArray := PackedVector3Array()
	var vc2AllUvArray := PackedVector2Array()
	var intAllIndexArray := PackedInt32Array()
	var intBonesArray := PackedInt32Array()
	var fltWeightsArray := PackedFloat32Array()
	var strUnknownArray := PackedStringArray()
	for dicPart in dicPartArray:
		var strCode: String = dicPart.code
		if not PART_BONES.has(strCode) and not strUnknownArray.has(strCode):
			strUnknownArray.append(strCode if strCode != "" else "?")
		var intCandidateArray := PackedInt32Array()
		for strBone in PART_BONES.get(strCode, DEFAULT_BONES):
			var intBone := nodSkeleton.find_bone(strBone)
			if intBone != -1:
				intCandidateArray.append(intBone)
		var intBase := vc3AllVertexArray.size()
		var vc3VertexArray: PackedVector3Array = dicPart.vertices
		vc3AllVertexArray.append_array(vc3VertexArray)
		var vc3NormalArray: PackedVector3Array = dicPart.normals
		if vc3NormalArray.size() != vc3VertexArray.size():
			vc3NormalArray.resize(vc3VertexArray.size())
			vc3NormalArray.fill(Vector3.UP)
		vc3AllNormalArray.append_array(vc3NormalArray)
		var vc2UvArray: PackedVector2Array = dicPart.uvs if dicPart.uvs != null else PackedVector2Array()
		if vc2UvArray.size() != vc3VertexArray.size():
			vc2UvArray.resize(vc3VertexArray.size())
		vc2AllUvArray.append_array(vc2UvArray)
		var intIndexArray: PackedInt32Array = dicPart.indices if dicPart.indices != null else PackedInt32Array()
		if intIndexArray.is_empty():
			for intIndex in vc3VertexArray.size():
				intIndexArray.append(intIndex)
		for intIndex in intIndexArray:
			intAllIndexArray.append(intBase + intIndex)
		for vc3Vertex in vc3VertexArray:
			_weigh(vc3Vertex, intCandidateArray, vc3HeadArray, vc3TailArray, intBonesArray, fltWeightsArray)

	var objArrays := []
	objArrays.resize(Mesh.ARRAY_MAX)
	objArrays[Mesh.ARRAY_VERTEX] = vc3AllVertexArray
	objArrays[Mesh.ARRAY_NORMAL] = vc3AllNormalArray
	objArrays[Mesh.ARRAY_TEX_UV] = vc2AllUvArray
	objArrays[Mesh.ARRAY_INDEX] = intAllIndexArray
	objArrays[Mesh.ARRAY_BONES] = intBonesArray
	objArrays[Mesh.ARRAY_WEIGHTS] = fltWeightsArray
	var resMesh := ArrayMesh.new()
	resMesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, objArrays)
	var resSkin := Skin.new()
	for intBone in intBoneCount:
		resSkin.add_named_bind(nodSkeleton.get_bone_name(intBone), trnGlobalArray[intBone].affine_inverse())

	var nodModel := _new_model_root()
	_add(nodModel, nodSkeleton, nodModel)
	var nodBody := MeshInstance3D.new()
	nodBody.name = "Body"
	nodBody.mesh = _save(resMesh, MESH_PATH)
	nodBody.skin = _save(resSkin, SKIN_PATH)
	_add(nodSkeleton, nodBody, nodModel)
	if not _restore_materials(nodBody):
		nodBody.material_override = _material(resOriginalMaterial)
	nodBody.skeleton = NodePath("..")
	nodRigRoot.free()
	var strReport := "unrigged: %d parts merged (%d vertices) and skinned to the zombie rig; joints fitted: %s" % [
			dicPartArray.size(), vc3AllVertexArray.size(), ", ".join(strFitArray)]
	if not strUnknownArray.is_empty():
		strReport += "; parts with no bone list (follow the chest): " + ", ".join(strUnknownArray)
	if texture_path() == "":
		strReport += "; no texture in %s yet, using a plain colour" % TEXTURES_DIR
	return {"model": nodModel, "report": strReport}


## Weights for one vertex: the two closest of the allowed bones, by distance
## to each bone's segment, blended so joints bend smoothly.
static func _weigh(vc3Vertex: Vector3, intCandidateArray: PackedInt32Array, vc3HeadArray: PackedVector3Array,
		vc3TailArray: PackedVector3Array, intBonesArray: PackedInt32Array, fltWeightsArray: PackedFloat32Array) -> void:
	var intBestA := intCandidateArray[0] if not intCandidateArray.is_empty() else 0
	var intBestB := -1
	var fltDistA := INF
	var fltDistB := INF
	for intBone in intCandidateArray:
		var fltDist := _segment_distance(vc3Vertex, vc3HeadArray[intBone], vc3TailArray[intBone])
		if fltDist < fltDistA:
			intBestB = intBestA if fltDistA < INF else -1
			fltDistB = fltDistA
			intBestA = intBone
			fltDistA = fltDist
		elif fltDist < fltDistB:
			intBestB = intBone
			fltDistB = fltDist
	var fltWeightA := 1.0
	var fltWeightB := 0.0
	if intBestB != -1:
		# equal distance -> half each; the second bone fades out once it is
		# BLEND_RANGE metres further away than the first
		var fltBlendRange := 0.06
		fltWeightB = clampf(0.5 - (fltDistB - fltDistA) / (2.0 * fltBlendRange), 0.0, 0.5)
		fltWeightA = 1.0 - fltWeightB
	intBonesArray.append_array([intBestA, maxi(intBestB, 0), 0, 0])
	fltWeightsArray.append_array([fltWeightA, fltWeightB, 0.0, 0.0])


static func _segment_distance(vc3Point: Vector3, vc3Head: Vector3, vc3Tail: Vector3) -> float:
	var vc3Segment := vc3Tail - vc3Head
	var fltLengthSq := vc3Segment.length_squared()
	var fltT := 0.0 if fltLengthSq < 0.000001 else clampf((vc3Point - vc3Head).dot(vc3Segment) / fltLengthSq, 0.0, 1.0)
	return vc3Point.distance_to(vc3Head + vc3Segment * fltT)


static func _transform_to(nodNode: Node3D, nodRoot: Node) -> Transform3D:
	var trnOut := Transform3D.IDENTITY
	var nodCurrent: Node = nodNode
	while nodCurrent != null and nodCurrent != nodRoot:
		if nodCurrent is Node3D:
			trnOut = (nodCurrent as Node3D).transform * trnOut
		nodCurrent = nodCurrent.get_parent()
	if nodRoot is Node3D:
		trnOut = (nodRoot as Node3D).transform * trnOut
	return trnOut


## nodNode's transform relative to its ancestor nodAncestor.
static func _transform_below(nodNode: Node3D, nodAncestor: Node) -> Transform3D:
	var trnOut := Transform3D.IDENTITY
	var nodCurrent: Node = nodNode
	while nodCurrent != null and nodCurrent != nodAncestor:
		if nodCurrent is Node3D:
			trnOut = (nodCurrent as Node3D).transform * trnOut
		nodCurrent = nodCurrent.get_parent()
	return trnOut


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
