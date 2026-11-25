class_name ZombieImporter
extends RefCounted
## Turns the zombie models in res://zombies/models/ into horde variants.
##
## import_models(): every skinned mesh in every model file becomes a
##   ZombieVariant (mesh + skin saved under res://zombies/variants/). The
##   first texture in res://zombies/textures/ becomes the shared body
##   material (res://zombies/materials/zombie_body.tres). Any more textures
##   are treated as recolours of the first: the importer finds the flat
##   colour areas the models use that change colour between them (for the
##   biker: trousers, shirt, vest) and turns them into tint groups, so each
##   zombie gets its own colours from the one texture. See
##   shaders/zombie_tint.gdshaderinc.
##   The roster (res://zombies/zombie_roster.tres) is rewritten to list the
##   models. Run this whenever you add a model. Existing variant files keep
##   their weight, material and model scale settings.
##   Boss models go in res://zombies/models/bosses/: they become variants
##   under res://zombies/variants/bosses/ and are listed in the boss roster
##   (res://zombies/boss_roster.tres) the same way. They use the same body
##   material (their surfaces count when finding tint groups) and must use
##   the zombie rig's bone names: every model is bound to the one shared
##   skeleton in zombie.tscn. A model whose own rig is taller gets a
##   ZombieVariant.fltModelScale so it keeps its size; the report says when
##   bones are missing or the proportions differ.
## build_base_scene(): (re)creates zombies/zombie.tscn with the rig of the
##   first model. Only needed if the rig changes; it overwrites edits.
## build_baker_scene(): (re)creates zombies/sprite_baker.tscn.
##
## Entry points: tools/import_zombies.gd (editor: File > Run in the script
## editor) and tools/import_zombies_cli.gd (command line).

const MODELS_DIR := "res://zombies/models"
const TEXTURES_DIR := "res://zombies/textures"
const MATERIALS_DIR := "res://zombies/materials"
const VARIANTS_DIR := "res://zombies/variants"
const ROSTER_PATH := "res://zombies/zombie_roster.tres"
const BOSS_MODELS_DIR := "res://zombies/models/bosses"
const BOSS_VARIANTS_DIR := "res://zombies/variants/bosses"
const BOSS_ROSTER_PATH := "res://zombies/boss_roster.tres"
const BASE_SCENE_PATH := "res://zombies/zombie.tscn"
const BAKER_SCENE_PATH := "res://zombies/sprite_baker.tscn"
const ANIMATIONS_PATH := "res://zombies/animations/zombie_animations.tres"
const BODY_MATERIAL_PATH := "res://zombies/materials/zombie_body.tres"
const BODY_SHADER := "res://shaders/zombie_body.gdshader"
const TINT_IDS_PATH := "res://zombies/materials/tint_ids.res"
const TINT_IDS_SIZE := 256
## Must match TINT_MAX_GROUPS / TINT_MAX_COLORS in zombie_tint.gdshaderinc.
const TINT_MAX_GROUPS := 3
const TINT_MAX_COLORS := 4
## A tint group must cover at least this share of the models' surface.
const TINT_MIN_AREA := 0.02
const MODEL_EXTENSIONS := ["fbx", "glb", "gltf", "blend"]
## The first biker FBX imports with scrambled normals (the importer reports
## "Clamped index" warnings), which shows as a patchwork of dark faces.
## Rebuilding normals from the geometry fixes it and keeps the flat-shaded
## look. Turn this off if a model's own normals are fine and hand-tuned.
const REGENERATE_NORMALS := true


static func texture_paths() -> PackedStringArray:
	var strOutArray := PackedStringArray()
	for strFile in DirAccess.get_files_at(TEXTURES_DIR):
		if strFile.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "tga"]:
			strOutArray.append(TEXTURES_DIR.path_join(strFile))
	strOutArray.sort()
	return strOutArray


static func model_paths(strDir := MODELS_DIR) -> PackedStringArray:
	var strOutArray := PackedStringArray()
	if not DirAccess.dir_exists_absolute(strDir):
		return strOutArray
	for strFile in DirAccess.get_files_at(strDir):
		if strFile.get_extension().to_lower() in MODEL_EXTENSIONS:
			strOutArray.append(strDir.path_join(strFile))
	strOutArray.sort()
	return strOutArray


## Returns a short report of what was imported.
static func import_models() -> String:
	var strReportArray := PackedStringArray()
	var resRig := _rig_info_of_base_scene()
	var resRoster := _import_dir(MODELS_DIR, VARIANTS_DIR, resRig, strReportArray)
	strReportArray.append("bosses:")
	var resBossRoster := _import_dir(BOSS_MODELS_DIR, BOSS_VARIANTS_DIR, resRig, strReportArray)
	var resMeshArray: Array[Mesh] = []
	for resVariantItem in resRoster.resVariantArray + resBossRoster.resVariantArray:
		resMeshArray.append(resVariantItem.resMesh)
	resRoster.resMaterial = _body_material(resMeshArray, strReportArray)
	resBossRoster.resMaterial = resRoster.resMaterial
	ResourceSaver.save(resRoster, ROSTER_PATH)
	ResourceSaver.save(resBossRoster, BOSS_ROSTER_PATH)
	strReportArray.append("roster: %d models, boss roster: %d models" % [
			resRoster.resVariantArray.size(), resBossRoster.resVariantArray.size()])
	return "\n".join(strReportArray)


## Every model in strModelsDir becomes a variant in strVariantsDir; returns
## a roster listing them (not saved yet, and without a material).
static func _import_dir(strModelsDir: String, strVariantsDir: String, dicRig: Dictionary, strReportArray: PackedStringArray) -> ZombieRoster:
	var resRoster := ZombieRoster.new()
	var strPathArray := model_paths(strModelsDir)
	if strPathArray.is_empty():
		strReportArray.append("no models in %s" % strModelsDir)
		return resRoster
	DirAccess.make_dir_recursive_absolute(strVariantsDir)
	for strPath in strPathArray:
		var resPacked := load(strPath) as PackedScene
		if resPacked == null:
			strReportArray.append("skipped %s (could not load)" % strPath)
			continue
		var nodRoot := resPacked.instantiate()
		var nodMeshArray := nodRoot.find_children("*", "MeshInstance3D", true, false)
		for nodNode in nodMeshArray:
			var nodMesh := nodNode as MeshInstance3D
			if nodMesh.mesh == null:
				continue
			var strId := nodMesh.name.to_snake_case() if nodMeshArray.size() > 1 else strPath.get_file().get_basename().to_snake_case()
			var strVariantPath := strVariantsDir.path_join(strId + ".tres")
			var resVariant: ZombieVariant
			var bolNew := true
			if ResourceLoader.exists(strVariantPath):
				resVariant = load(strVariantPath) as ZombieVariant
				bolNew = resVariant == null
			if resVariant == null:
				resVariant = ZombieVariant.new()
			resVariant.strDisplayName = strId
			var resMesh := _with_fresh_normals(nodMesh.mesh) if REGENERATE_NORMALS else nodMesh.mesh
			resVariant.resMesh = _save_copy(resMesh, strVariantsDir.path_join(strId + "_mesh.res"))
			resVariant.resSkin = _save_copy(nodMesh.skin, strVariantsDir.path_join(strId + "_skin.res")) if nodMesh.skin else null
			var strRigNote := _check_rig(nodMesh, nodRoot, dicRig)
			var fltRigScale := _rig_scale(nodRoot, dicRig)
			if bolNew and fltRigScale > 0.0:
				resVariant.fltModelScale = snappedf(fltRigScale, 0.01)
			ResourceSaver.save(resVariant, strVariantPath)
			resRoster.resVariantArray.append(load(strVariantPath))
			strReportArray.append("%s -> %s (model scale %.2f%s)%s" % [strPath.get_file(), strVariantPath,
					resVariant.fltModelScale, "" if bolNew or fltRigScale <= 0.0 or absf(fltRigScale - resVariant.fltModelScale) < 0.01
					else ", kept; its rig measures %.2f" % fltRigScale,
					"" if strRigNote == "" else "\n    WARNING: " + strRigNote])
		nodRoot.free()
	return resRoster


## The shared rig the models are bound to (zombie.tscn's GeneralSkeleton):
## { "bones": { bone name: true }, "head_height": metres from the ground }.
static func _rig_info_of_base_scene() -> Dictionary:
	var dicRig := {"bones": {}, "head_height": 0.0, "pelvis_height": 0.0}
	if not ResourceLoader.exists(BASE_SCENE_PATH):
		return dicRig
	var nodZombie := (load(BASE_SCENE_PATH) as PackedScene).instantiate()
	var nodSkeleton := nodZombie.find_children("*", "Skeleton3D", true, false)
	if not nodSkeleton.is_empty():
		var nodRig := nodSkeleton[0] as Skeleton3D
		for intBone in nodRig.get_bone_count():
			dicRig.bones[nodRig.get_bone_name(intBone)] = true
		dicRig.head_height = _bone_height(nodRig, nodZombie, "head")
		dicRig.pelvis_height = _bone_height(nodRig, nodZombie, "Pelvis")
	nodZombie.free()
	return dicRig


## Height of a bone above the model's origin, in the model's own units
## after its node transforms (an FBX in centimetres scaled by 0.01 still
## measures in metres). 0 if there is no such bone.
static func _bone_height(nodSkeleton: Skeleton3D, nodRoot: Node, strBone: String) -> float:
	var intHead := nodSkeleton.find_bone(strBone)
	if intHead == -1:
		return 0.0
	var trnToRoot := Transform3D.IDENTITY
	var nodNode: Node = nodSkeleton
	while nodNode and nodNode != nodRoot:
		if nodNode is Node3D:
			trnToRoot = (nodNode as Node3D).transform * trnToRoot
		nodNode = nodNode.get_parent()
	return (trnToRoot * nodSkeleton.get_bone_global_rest(intHead).origin).y


## How much taller the model's own rig is than the shared one (0 if it
## can't tell).
static func _rig_scale(nodRoot: Node, dicRig: Dictionary) -> float:
	var nodSkeletonArray := nodRoot.find_children("*", "Skeleton3D", true, false)
	if nodSkeletonArray.is_empty() or dicRig.head_height <= 0.0:
		return 0.0
	var fltHead := _bone_height(nodSkeletonArray[0] as Skeleton3D, nodRoot, "head")
	return fltHead / dicRig.head_height if fltHead > 0.0 else 0.0


## "" if the mesh can be bound to the shared rig, else what's wrong.
static func _check_rig(nodMesh: MeshInstance3D, nodRoot: Node, dicRig: Dictionary) -> String:
	if dicRig.bones.is_empty():
		return ""
	if nodMesh.skin == null:
		return "the mesh has no skin, so it won't animate"
	var strMissingArray := PackedStringArray()
	for intBind in nodMesh.skin.get_bind_count():
		var strBone := String(nodMesh.skin.get_bind_name(intBind))
		if strBone != "" and not dicRig.bones.has(strBone):
			strMissingArray.append(strBone)
	if strMissingArray.is_empty():
		# Same bones: check the proportions (legs vs whole body). The mesh is
		# fitted onto the shared skeleton, so a different build gets the
		# normal zombie's joint positions (scaled by fltModelScale).
		var nodSkeletonArray := nodRoot.find_children("*", "Skeleton3D", true, false)
		if nodSkeletonArray.is_empty() or dicRig.pelvis_height <= 0.0 or dicRig.head_height <= 0.0:
			return ""
		var nodOwn := nodSkeletonArray[0] as Skeleton3D
		var fltHeadRatio: float = _bone_height(nodOwn, nodRoot, "head") / dicRig.head_height
		var fltPelvisRatio: float = _bone_height(nodOwn, nodRoot, "Pelvis") / dicRig.pelvis_height
		if fltHeadRatio > 0.0 and absf(fltPelvisRatio / fltHeadRatio - 1.0) > 0.08:
			return ("its proportions differ from the zombie rig (legs %.0f%% of the zombie's, whole body %.0f%%): it is fitted"
					+ " onto the zombie's skeleton, so check its shape in game") % [fltPelvisRatio * 100.0, fltHeadRatio * 100.0]
		return ""
	return "%d of its bones aren't in the zombie rig (%s%s), so those parts won't follow the animations" % [
			strMissingArray.size(), ", ".join(strMissingArray.slice(0, 6)), ", ..." if strMissingArray.size() > 6 else ""]


static func build_animations() -> String:
	var nodSkeleton := _reference_skeleton()
	if nodSkeleton == null:
		return "no model with a Skeleton3D in " + MODELS_DIR
	var resLibrary := ZombieAnimations.build(nodSkeleton, "%GeneralSkeleton")
	_free_import(nodSkeleton)
	DirAccess.make_dir_recursive_absolute(ANIMATIONS_PATH.get_base_dir())
	var intError := ResourceSaver.save(resLibrary, ANIMATIONS_PATH)
	return "animations (%s) -> %s: %s" % [", ".join(resLibrary.get_animation_list()), ANIMATIONS_PATH, error_string(intError)]


static func build_base_scene() -> String:
	var nodSource := _reference_skeleton()
	if nodSource == null:
		return "no model with a Skeleton3D in " + MODELS_DIR
	var resRoster := load(ROSTER_PATH) as ZombieRoster

	var nodZombie := CharacterBody3D.new()
	nodZombie.name = "Zombie"
	nodZombie.set_script(load("res://zombies/zombie.gd"))
	nodZombie.collision_layer = 2  # "zombies": hit detection finds them, nothing collides
	nodZombie.collision_mask = 0

	var resCapsule := CapsuleShape3D.new()
	resCapsule.radius = 0.32
	resCapsule.height = 1.8
	var nodCollision := CollisionShape3D.new()
	nodCollision.name = "CollisionShape3D"
	nodCollision.shape = resCapsule
	nodCollision.position.y = 0.9
	_add(nodZombie, nodCollision)

	var nodModel := Node3D.new()
	nodModel.name = "Model"
	nodModel.rotation.y = PI  # the models face +Z; the horde moves things along -Z
	_add(nodZombie, nodModel)

	var nodSkeleton := Skeleton3D.new()
	nodSkeleton.name = "GeneralSkeleton"
	for intBone in nodSource.get_bone_count():
		nodSkeleton.add_bone(nodSource.get_bone_name(intBone))
	for intBone in nodSource.get_bone_count():
		nodSkeleton.set_bone_parent(intBone, nodSource.get_bone_parent(intBone))
		nodSkeleton.set_bone_rest(intBone, nodSource.get_bone_rest(intBone))
		nodSkeleton.set_bone_pose(intBone, nodSource.get_bone_rest(intBone))
	_add(nodModel, nodSkeleton)
	nodSkeleton.unique_name_in_owner = true

	var nodBody := MeshInstance3D.new()
	nodBody.name = "Body"
	# zombies get blob shadows from the horde instead (see shaders/zombie_blob.gdshader)
	nodBody.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if resRoster and not resRoster.resVariantArray.is_empty():
		nodBody.mesh = resRoster.resVariantArray[0].resMesh
		nodBody.skin = resRoster.resVariantArray[0].resSkin
		nodBody.material_override = resRoster.material_of(0)
	_add(nodSkeleton, nodBody)
	nodBody.skeleton = NodePath("..")

	var nodAnim := AnimationPlayer.new()
	nodAnim.name = "AnimationPlayer"
	_add(nodZombie, nodAnim)
	nodAnim.add_animation_library("", load(ANIMATIONS_PATH))

	_free_import(nodSource)
	var intError := _save_scene(nodZombie, BASE_SCENE_PATH)
	return "base scene -> %s: %s" % [BASE_SCENE_PATH, error_string(intError)]


static func build_baker_scene() -> String:
	var nodBaker := Node.new()
	nodBaker.name = "SpriteBaker"
	nodBaker.set_script(load("res://zombies/sprite_baker.gd"))

	var nodViewport := SubViewport.new()
	nodViewport.name = "SubViewport"
	nodViewport.size = Vector2i(SpriteBaker.cell_width(SpriteBaker.DEFAULT_CELL_HEIGHT), SpriteBaker.DEFAULT_CELL_HEIGHT)
	nodViewport.transparent_bg = true
	nodViewport.own_world_3d = true
	nodViewport.msaa_3d = Viewport.MSAA_4X
	nodViewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_add(nodBaker, nodViewport)

	# The zombie is drawn unlit, so lighting here doesn't matter; the
	# environment keeps the output exact (linear tonemap, no glow or fog).
	var resEnvironment := Environment.new()
	resEnvironment.background_mode = Environment.BG_CLEAR_COLOR
	resEnvironment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	resEnvironment.tonemap_exposure = 1.0
	var nodWorldEnvironment := WorldEnvironment.new()
	nodWorldEnvironment.name = "WorldEnvironment"
	nodWorldEnvironment.environment = resEnvironment
	_add(nodViewport, nodWorldEnvironment)

	var nodCamera := Camera3D.new()
	nodCamera.name = "Camera3D"
	nodCamera.projection = Camera3D.PROJECTION_ORTHOGONAL
	nodCamera.size = SpriteBaker.CAPTURE_H
	nodCamera.near = 0.1
	nodCamera.far = 20.0
	nodCamera.position = Vector3(0, 1.0, 5.0)
	nodCamera.current = true
	_add(nodViewport, nodCamera)

	var nodZombie := (load(BASE_SCENE_PATH) as PackedScene).instantiate()
	nodZombie.name = "Zombie"
	nodViewport.add_child(nodZombie)
	nodZombie.owner = nodBaker

	SpriteBaker.build_status_ui(nodBaker, true)

	var intError := _save_scene(nodBaker, BAKER_SCENE_PATH)
	return "baker scene -> %s: %s" % [BAKER_SCENE_PATH, error_string(intError)]


# --- helpers ------------------------------------------------------------------

static func _reference_skeleton() -> Skeleton3D:
	for strPath in model_paths():
		var resPacked := load(strPath) as PackedScene
		if resPacked == null:
			continue
		var nodRoot := resPacked.instantiate()
		var nodFoundArray := nodRoot.find_children("*", "Skeleton3D", true, false)
		if not nodFoundArray.is_empty():
			return nodFoundArray[0] as Skeleton3D  # caller frees via _free_import
		nodRoot.free()
	return null


static func _with_fresh_normals(resSource: Mesh) -> Mesh:
	var resOut := ArrayMesh.new()
	for intSurface in resSource.get_surface_count():
		var objSurfaceArray := resSource.surface_get_arrays(intSurface)
		var vc3VertexArray: PackedVector3Array = objSurfaceArray[Mesh.ARRAY_VERTEX]
		var intIndexArray: PackedInt32Array = objSurfaceArray[Mesh.ARRAY_INDEX] if objSurfaceArray[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if intIndexArray.is_empty():
			intIndexArray.resize(vc3VertexArray.size())
			for intIndex in vc3VertexArray.size():
				intIndexArray[intIndex] = intIndex
		var vc3NormalArray := PackedVector3Array()
		vc3NormalArray.resize(vc3VertexArray.size())
		# Area-weighted face normals summed per vertex. Godot's front faces
		# wind clockwise, hence (c - a) x (b - a).
		for intTriangle in range(0, intIndexArray.size() - 2, 3):
			var intA := intIndexArray[intTriangle]
			var intB := intIndexArray[intTriangle + 1]
			var intC := intIndexArray[intTriangle + 2]
			var vc3Normal := (vc3VertexArray[intC] - vc3VertexArray[intA]).cross(vc3VertexArray[intB] - vc3VertexArray[intA])
			vc3NormalArray[intA] += vc3Normal
			vc3NormalArray[intB] += vc3Normal
			vc3NormalArray[intC] += vc3Normal
		for intIndex in vc3NormalArray.size():
			vc3NormalArray[intIndex] = vc3NormalArray[intIndex].normalized() if vc3NormalArray[intIndex].length_squared() > 0.0 else Vector3.UP
		objSurfaceArray[Mesh.ARRAY_NORMAL] = vc3NormalArray
		objSurfaceArray[Mesh.ARRAY_TANGENT] = null  # stale now; not needed without normal maps
		var intFlags: int = resSource.surface_get_format(intSurface) & ~Mesh.ARRAY_FORMAT_TANGENT
		# keep only the flag bits (compression/8-weights), not the array mask
		intFlags &= ~((1 << Mesh.ARRAY_MAX) - 1)
		resOut.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, objSurfaceArray, [], {}, intFlags)
		resOut.surface_set_material(intSurface, resSource.surface_get_material(intSurface))
	return resOut


static func _free_import(nodSkeleton: Node) -> void:
	var nodRoot := nodSkeleton.owner if nodSkeleton.owner else nodSkeleton
	nodRoot.free()


## The shared body material. Keeps an existing one (and any edits to it),
## only filling in the texture and tint groups.
static func _body_material(resMeshArray: Array[Mesh], strReportArray: PackedStringArray) -> Material:
	var resMaterial: ShaderMaterial
	if ResourceLoader.exists(BODY_MATERIAL_PATH):
		resMaterial = load(BODY_MATERIAL_PATH) as ShaderMaterial
	if resMaterial == null:
		resMaterial = ShaderMaterial.new()
		resMaterial.shader = load(BODY_SHADER)
	var strTextureArray := texture_paths()
	if not strTextureArray.is_empty():
		resMaterial.set_shader_parameter("albedo_texture", load(strTextureArray[0]))
		strReportArray.append("%s -> %s" % [strTextureArray[0].get_file(), BODY_MATERIAL_PATH])
	var dicGroupArray := _find_tint_groups(strTextureArray, resMeshArray) if strTextureArray.size() > 1 else []
	_apply_tint_groups(resMaterial, dicGroupArray, strTextureArray, strReportArray)
	DirAccess.make_dir_recursive_absolute(BODY_MATERIAL_PATH.get_base_dir())
	ResourceSaver.save(resMaterial, BODY_MATERIAL_PATH)
	return load(BODY_MATERIAL_PATH)


## Finds flat colour areas the models use whose colour changes between the
## textures. Areas that only get lighter or darker (the skin, in the biker
## textures) are skipped. Returns up to TINT_MAX_GROUPS groups, biggest
## first, each {"colors": one sRGB Color per texture, "area": share of the
## models' surface}.
static func _find_tint_groups(strPathArray: PackedStringArray, resMeshArray: Array[Mesh]) -> Array:
	var dicTextures := _load_textures(strPathArray)
	if dicTextures.is_empty():
		return []
	var dicArea := {}
	var dicColors := {}
	var fltTotal := 0.0
	for resMesh in resMeshArray:
		for intSurface in resMesh.get_surface_count():
			var objSurfaceArray := resMesh.surface_get_arrays(intSurface)
			var vc3VertexArray: PackedVector3Array = objSurfaceArray[Mesh.ARRAY_VERTEX]
			var vc2UvArray: PackedVector2Array = objSurfaceArray[Mesh.ARRAY_TEX_UV]
			if vc2UvArray.is_empty():
				continue
			var intIndexArray: PackedInt32Array = objSurfaceArray[Mesh.ARRAY_INDEX] if objSurfaceArray[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			for intTriangle in range(0, intIndexArray.size() - 2, 3):
				var intA := intIndexArray[intTriangle]
				var intB := intIndexArray[intTriangle + 1]
				var intC := intIndexArray[intTriangle + 2]
				var fltArea := (vc3VertexArray[intB] - vc3VertexArray[intA]).cross(vc3VertexArray[intC] - vc3VertexArray[intA]).length() * 0.5
				fltTotal += fltArea
				var vc2Uv := (vc2UvArray[intA] + vc2UvArray[intB] + vc2UvArray[intC]) / 3.0
				var colColorArray := _texel_colors(dicTextures, vc2Uv)
				if not _is_tint_candidate(colColorArray):
					continue
				var strKey := _colors_key(colColorArray)
				dicArea[strKey] = dicArea.get(strKey, 0.0) + fltArea
				dicColors[strKey] = colColorArray
	var strKeyArray := dicArea.keys()
	strKeyArray.sort_custom(func(strKeyA, strKeyB): return dicArea[strKeyA] > dicArea[strKeyB])
	var dicGroupArray := []
	for strKey in strKeyArray:
		if dicGroupArray.size() == TINT_MAX_GROUPS or dicArea[strKey] < fltTotal * TINT_MIN_AREA:
			break
		dicGroupArray.append({"colors": dicColors[strKey], "area": dicArea[strKey] / fltTotal})
	return dicGroupArray


static func _apply_tint_groups(resMaterial: ShaderMaterial, dicGroupArray: Array, strPathArray: PackedStringArray, strReportArray: PackedStringArray) -> void:
	var vc3BaseArray := PackedVector3Array()
	vc3BaseArray.resize(TINT_MAX_GROUPS)
	var vc3PaletteArray := PackedVector3Array()
	vc3PaletteArray.resize(TINT_MAX_GROUPS * TINT_MAX_COLORS)
	var fltCountArray := PackedFloat32Array()
	fltCountArray.resize(TINT_MAX_GROUPS)
	for intGroup in dicGroupArray.size():
		var colColorArray: Array = dicGroupArray[intGroup].colors
		var colBase: Color = colColorArray[0].srgb_to_linear()
		vc3BaseArray[intGroup] = Vector3(colBase.r, colBase.g, colBase.b)
		var colUniqueArray: Array[Color] = []
		for colColor: Color in colColorArray:
			var bolDuplicate := false
			for colUnique in colUniqueArray:
				if _color_close(colUnique, colColor):
					bolDuplicate = true
			if not bolDuplicate and colUniqueArray.size() < TINT_MAX_COLORS:
				colUniqueArray.append(colColor)
		for intColor in colUniqueArray.size():
			var colLinear := colUniqueArray[intColor].srgb_to_linear()
			vc3PaletteArray[intGroup * TINT_MAX_COLORS + intColor] = Vector3(colLinear.r, colLinear.g, colLinear.b)
		fltCountArray[intGroup] = colUniqueArray.size()
		strReportArray.append("tint group %d: %.0f%% of the body, colours %s" % [
			intGroup + 1, dicGroupArray[intGroup].area * 100.0, ", ".join(colUniqueArray.map(func(colColor): return "#" + colColor.to_html(false)))])
	resMaterial.set_shader_parameter("tint_group_count", dicGroupArray.size())
	resMaterial.set_shader_parameter("tint_base", vc3BaseArray)
	resMaterial.set_shader_parameter("tint_colors", vc3PaletteArray)
	resMaterial.set_shader_parameter("tint_color_count", fltCountArray)
	if not dicGroupArray.is_empty():
		resMaterial.set_shader_parameter("tint_ids", _build_tint_ids(dicGroupArray, _load_textures(strPathArray)))
	if dicGroupArray.is_empty():
		strReportArray.append("no tint groups (add recoloured copies of the texture to find some)")


## Low-resolution map of where each group's colour is in the texture. A
## cell is marked if any texel in it matches; the shader's colour check
## trims the edges back to the exact texels.
static func _build_tint_ids(dicGroupArray: Array, dicTextures: Dictionary) -> Texture2D:
	var intWidth: int = dicTextures.width
	var intHeight: int = dicTextures.height
	var resIds := Image.create(TINT_IDS_SIZE, TINT_IDS_SIZE, false, Image.FORMAT_L8)
	var intDataArray: Array = dicTextures.data
	var intBaseDataArray: PackedByteArray = intDataArray[0]
	var intBaseArray: Array[PackedInt32Array] = []
	for dicGroup in dicGroupArray:
		var colColor: Color = dicGroup.colors[0]
		intBaseArray.append(PackedInt32Array([colColor.r8, colColor.g8, colColor.b8]))
	for intY in intHeight:
		var intCellY := floori(float(intY * TINT_IDS_SIZE) / intHeight)
		for intX in intWidth:
			var intOffset := (intY * intWidth + intX) * 3
			var intRed := intBaseDataArray[intOffset]
			var intGreen := intBaseDataArray[intOffset + 1]
			var intBlue := intBaseDataArray[intOffset + 2]
			for intGroup in dicGroupArray.size():
				var intBaseColorArray := intBaseArray[intGroup]
				if absi(intRed - intBaseColorArray[0]) + absi(intGreen - intBaseColorArray[1]) + absi(intBlue - intBaseColorArray[2]) > 12:
					continue
				var bolAllMatch := true
				for intTexture in range(1, intDataArray.size()):
					var colColor: Color = dicGroupArray[intGroup].colors[intTexture]
					var intTextureDataArray: PackedByteArray = intDataArray[intTexture]
					if absi(intTextureDataArray[intOffset] - colColor.r8) + absi(intTextureDataArray[intOffset + 1] - colColor.g8) + absi(intTextureDataArray[intOffset + 2] - colColor.b8) > 12:
						bolAllMatch = false
						break
				if bolAllMatch:
					resIds.set_pixel(floori(float(intX * TINT_IDS_SIZE) / intWidth), intCellY, Color8(intGroup + 1, 0, 0))
					break
	DirAccess.make_dir_recursive_absolute(TINT_IDS_PATH.get_base_dir())
	ResourceSaver.save(ImageTexture.create_from_image(resIds), TINT_IDS_PATH)
	return load(TINT_IDS_PATH)


## {"width", "height", "data": one RGB8 PackedByteArray per texture}, or
## {} if the textures can't be read or differ in size.
static func _load_textures(strPathArray: PackedStringArray) -> Dictionary:
	var intDataArray := []
	var objSize := Vector2i.ZERO
	for strPath in strPathArray:
		var resImage := Image.load_from_file(ProjectSettings.globalize_path(strPath))
		if resImage == null:
			return {}
		resImage.convert(Image.FORMAT_RGB8)
		if objSize == Vector2i.ZERO:
			objSize = resImage.get_size()
		elif resImage.get_size() != objSize:
			push_warning("ZombieImporter: %s is a different size from the first texture; skipping tint groups." % strPath)
			return {}
		intDataArray.append(resImage.get_data())
	return {"width": objSize.x, "height": objSize.y, "data": intDataArray}


static func _texel_colors(dicTextures: Dictionary, vc2Uv: Vector2) -> Array:
	var intWidth: int = dicTextures.width
	var intHeight: int = dicTextures.height
	var intX := clampi(int(fposmod(vc2Uv.x, 1.0) * intWidth), 0, intWidth - 1)
	var intY := clampi(int(fposmod(vc2Uv.y, 1.0) * intHeight), 0, intHeight - 1)
	var intOffset := (intY * intWidth + intX) * 3
	var colOutArray := []
	for intTextureDataArray: PackedByteArray in dicTextures.data:
		colOutArray.append(Color8(intTextureDataArray[intOffset], intTextureDataArray[intOffset + 1], intTextureDataArray[intOffset + 2]))
	return colOutArray


## True if some texture changes this colour's hue, not just its brightness.
static func _is_tint_candidate(colColorArray: Array) -> bool:
	var colBase: Color = colColorArray[0]
	for intTexture in range(1, colColorArray.size()):
		var colColor: Color = colColorArray[intTexture]
		if _color_close(colBase, colColor):
			continue
		var fltRatioR := (colColor.r + 0.02) / (colBase.r + 0.02)
		var fltRatioG := (colColor.g + 0.02) / (colBase.g + 0.02)
		var fltRatioB := (colColor.b + 0.02) / (colBase.b + 0.02)
		if maxf(fltRatioR, maxf(fltRatioG, fltRatioB)) - minf(fltRatioR, minf(fltRatioG, fltRatioB)) > 0.12:
			return true
	return false


static func _color_close(colA: Color, colB: Color) -> bool:
	return absi(colA.r8 - colB.r8) + absi(colA.g8 - colB.g8) + absi(colA.b8 - colB.b8) <= 12


static func _colors_key(colColorArray: Array) -> String:
	var strPartArray := PackedStringArray()
	for colColor: Color in colColorArray:
		strPartArray.append("%d,%d,%d" % [colColor.r8 >> 3, colColor.g8 >> 3, colColor.b8 >> 3])
	return "|".join(strPartArray)


static func _save_copy(resResource: Resource, strPath: String) -> Resource:
	var resCopy := resResource.duplicate(true)
	ResourceSaver.save(resCopy, strPath)
	return load(strPath)


static func _add(nodParent: Node, nodChild: Node) -> void:
	nodParent.add_child(nodChild)
	var nodOwner := nodParent if nodParent.owner == null else nodParent.owner
	nodChild.owner = nodOwner


static func _save_scene(nodRoot: Node, strPath: String) -> Error:
	var resPacked := PackedScene.new()
	var intError := resPacked.pack(nodRoot)
	if intError == OK:
		intError = ResourceSaver.save(resPacked, strPath)
	nodRoot.free()
	return intError
