class_name ZombieImporter
extends RefCounted
## Turns the zombie models in res://zombies/models/ into horde variants.
##
## import_models(): every skinned mesh in every model file becomes a
##   ZombieVariant (mesh + skin saved under res://zombies/variants/); every
##   texture in res://zombies/textures/ gets a material (saved under
##   res://zombies/materials/); the roster (res://zombies/zombie_roster.tres)
##   is rewritten to list them, and zombies pick a model and a material each.
##   Run this whenever you add a model. Existing variant files keep their
##   weight and material settings.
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
const BASE_SCENE_PATH := "res://zombies/zombie.tscn"
const BAKER_SCENE_PATH := "res://zombies/sprite_baker.tscn"
const ANIMATIONS_PATH := "res://zombies/animations/zombie_animations.tres"
const DEFAULT_MATERIAL_PATH := "res://zombies/materials/zombie_material.tres"
const MODEL_EXTENSIONS := ["fbx", "glb", "gltf", "blend"]
## The first biker FBX imports with scrambled normals (the importer reports
## "Clamped index" warnings), which shows as a patchwork of dark faces.
## Rebuilding normals from the geometry fixes it and keeps the flat-shaded
## look. Turn this off if a model's own normals are fine and hand-tuned.
const REGENERATE_NORMALS := true


static func texture_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(TEXTURES_DIR):
		if f.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "tga"]:
			out.append(TEXTURES_DIR.path_join(f))
	out.sort()
	return out


static func model_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(MODELS_DIR):
		if f.get_extension().to_lower() in MODEL_EXTENSIONS:
			out.append(MODELS_DIR.path_join(f))
	out.sort()
	return out


## Returns a short report of what was imported.
static func import_models() -> String:
	DirAccess.make_dir_recursive_absolute(VARIANTS_DIR)
	var material := _default_material()
	var roster := ZombieRoster.new()
	var report := PackedStringArray()
	for path in model_paths():
		var packed := load(path) as PackedScene
		if packed == null:
			report.append("skipped %s (could not load)" % path)
			continue
		var root := packed.instantiate()
		var meshes := root.find_children("*", "MeshInstance3D", true, false)
		for node in meshes:
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			var id := mi.name.to_snake_case() if meshes.size() > 1 else path.get_file().get_basename().to_snake_case()
			var variant_path := VARIANTS_DIR.path_join(id + ".tres")
			var variant: ZombieVariant
			if ResourceLoader.exists(variant_path):
				variant = load(variant_path) as ZombieVariant
			if variant == null:
				variant = ZombieVariant.new()
				variant.material_override = material
			variant.display_name = id
			var mesh := _with_fresh_normals(mi.mesh) if REGENERATE_NORMALS else mi.mesh
			variant.mesh = _save_copy(mesh, VARIANTS_DIR.path_join(id + "_mesh.res"))
			variant.skin = _save_copy(mi.skin, VARIANTS_DIR.path_join(id + "_skin.res")) if mi.skin else null
			ResourceSaver.save(variant, variant_path)
			roster.variants.append(load(variant_path))
			report.append("%s -> %s" % [path.get_file(), variant_path])
		root.free()
	for tex_path in texture_paths():
		var mat_path := MATERIALS_DIR.path_join(tex_path.get_file().get_basename().to_snake_case() + ".tres")
		if not ResourceLoader.exists(mat_path):
			var m := StandardMaterial3D.new()
			m.albedo_texture = load(tex_path)
			m.roughness = 0.9
			ResourceSaver.save(m, mat_path)
		roster.materials.append(load(mat_path))
		report.append("%s -> %s" % [tex_path.get_file(), mat_path])
	ResourceSaver.save(roster, ROSTER_PATH)
	report.append("roster: %d models x %d materials = %d looks" % [
		roster.variants.size(), roster.material_count(), roster.appearance_count()])
	return "\n".join(report)


static func build_animations() -> String:
	var skeleton := _reference_skeleton()
	if skeleton == null:
		return "no model with a Skeleton3D in " + MODELS_DIR
	var lib := ZombieAnimations.build(skeleton, "%GeneralSkeleton")
	_free_import(skeleton)
	DirAccess.make_dir_recursive_absolute(ANIMATIONS_PATH.get_base_dir())
	var err := ResourceSaver.save(lib, ANIMATIONS_PATH)
	return "animations (%s) -> %s: %s" % [", ".join(lib.get_animation_list()), ANIMATIONS_PATH, error_string(err)]


static func build_base_scene() -> String:
	var src := _reference_skeleton()
	if src == null:
		return "no model with a Skeleton3D in " + MODELS_DIR
	var roster := load(ROSTER_PATH) as ZombieRoster

	var zombie := CharacterBody3D.new()
	zombie.name = "Zombie"
	zombie.set_script(load("res://zombies/zombie.gd"))
	zombie.collision_layer = 2  # "zombies": hit detection finds them, nothing collides
	zombie.collision_mask = 0

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.8
	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = capsule
	col.position.y = 0.9
	_add(zombie, col)

	var model := Node3D.new()
	model.name = "Model"
	model.rotation.y = PI  # the models face +Z; the horde moves things along -Z
	_add(zombie, model)

	var skeleton := Skeleton3D.new()
	skeleton.name = "GeneralSkeleton"
	for b in src.get_bone_count():
		skeleton.add_bone(src.get_bone_name(b))
	for b in src.get_bone_count():
		skeleton.set_bone_parent(b, src.get_bone_parent(b))
		skeleton.set_bone_rest(b, src.get_bone_rest(b))
		skeleton.set_bone_pose(b, src.get_bone_rest(b))
	_add(model, skeleton)
	skeleton.unique_name_in_owner = true

	var body := MeshInstance3D.new()
	body.name = "Body"
	if roster and not roster.variants.is_empty():
		body.mesh = roster.variants[0].mesh
		body.skin = roster.variants[0].skin
		body.material_override = roster.material_of(0)
	_add(skeleton, body)
	body.skeleton = NodePath("..")

	var anim := AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	_add(zombie, anim)
	anim.add_animation_library("", load(ANIMATIONS_PATH))

	_free_import(src)
	var err := _save_scene(zombie, BASE_SCENE_PATH)
	return "base scene -> %s: %s" % [BASE_SCENE_PATH, error_string(err)]


static func build_baker_scene() -> String:
	var baker := Node.new()
	baker.name = "SpriteBaker"
	baker.set_script(load("res://zombies/sprite_baker.gd"))

	var vp := SubViewport.new()
	vp.name = "SubViewport"
	vp.size = Vector2i(128, 128)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_add(baker, vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	_add(vp, world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_color = Color(1.0, 0.85, 0.7)
	_add(vp, sun)

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	cam.near = 0.1
	cam.far = 20.0
	cam.position = Vector3(0, 1.0, 5.0)
	cam.current = true
	_add(vp, cam)

	var zombie := (load(BASE_SCENE_PATH) as PackedScene).instantiate()
	zombie.name = "Zombie"
	vp.add_child(zombie)
	zombie.owner = baker

	var err := _save_scene(baker, BAKER_SCENE_PATH)
	return "baker scene -> %s: %s" % [BAKER_SCENE_PATH, error_string(err)]


# --- helpers ------------------------------------------------------------------

static func _reference_skeleton() -> Skeleton3D:
	for path in model_paths():
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var root := packed.instantiate()
		var found := root.find_children("*", "Skeleton3D", true, false)
		if not found.is_empty():
			return found[0] as Skeleton3D  # caller frees via _free_import
		root.free()
	return null


static func _with_fresh_normals(src: Mesh) -> Mesh:
	var out := ArrayMesh.new()
	for surface in src.get_surface_count():
		var arrays := src.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			indices.resize(verts.size())
			for i in verts.size():
				indices[i] = i
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		# Area-weighted face normals summed per vertex. Godot's front faces
		# wind clockwise, hence (c - a) x (b - a).
		for t in range(0, indices.size() - 2, 3):
			var ia := indices[t]
			var ib := indices[t + 1]
			var ic := indices[t + 2]
			var n := (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
			normals[ia] += n
			normals[ib] += n
			normals[ic] += n
		for i in normals.size():
			normals[i] = normals[i].normalized() if normals[i].length_squared() > 0.0 else Vector3.UP
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TANGENT] = null  # stale now; not needed without normal maps
		var flags: int = src.surface_get_format(surface) & ~Mesh.ARRAY_FORMAT_TANGENT
		# keep only the flag bits (compression/8-weights), not the array mask
		flags &= ~((1 << Mesh.ARRAY_MAX) - 1)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		out.surface_set_material(surface, src.surface_get_material(surface))
	return out


static func _free_import(sk: Node) -> void:
	var root := sk.owner if sk.owner else sk
	root.free()


static func _default_material() -> Material:
	if ResourceLoader.exists(DEFAULT_MATERIAL_PATH):
		return load(DEFAULT_MATERIAL_PATH)
	DirAccess.make_dir_recursive_absolute(DEFAULT_MATERIAL_PATH.get_base_dir())
	var m := StandardMaterial3D.new()
	# Stand-in until the model's texture is added: set albedo_texture here.
	m.albedo_color = Color(0.55, 0.6, 0.5)
	m.roughness = 0.9
	ResourceSaver.save(m, DEFAULT_MATERIAL_PATH)
	return load(DEFAULT_MATERIAL_PATH)


static func _save_copy(res: Resource, path: String) -> Resource:
	var copy := res.duplicate(true)
	ResourceSaver.save(copy, path)
	return load(path)


static func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	var owner_node := parent if parent.owner == null else parent.owner
	child.owner = owner_node


static func _save_scene(root: Node, path: String) -> Error:
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, path)
	root.free()
	return err
