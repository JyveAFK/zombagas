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
##   their weight and material settings.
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
			variant.display_name = id
			var mesh := _with_fresh_normals(mi.mesh) if REGENERATE_NORMALS else mi.mesh
			variant.mesh = _save_copy(mesh, VARIANTS_DIR.path_join(id + "_mesh.res"))
			variant.skin = _save_copy(mi.skin, VARIANTS_DIR.path_join(id + "_skin.res")) if mi.skin else null
			ResourceSaver.save(variant, variant_path)
			roster.variants.append(load(variant_path))
			report.append("%s -> %s" % [path.get_file(), variant_path])
		root.free()
	var meshes: Array[Mesh] = []
	for v in roster.variants:
		meshes.append(v.mesh)
	roster.material = _body_material(meshes, report)
	ResourceSaver.save(roster, ROSTER_PATH)
	report.append("roster: %d models" % roster.variants.size())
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
	vp.size = Vector2i(SpriteBaker.CELL_W, SpriteBaker.CELL_H)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_add(baker, vp)

	# The zombie is drawn unlit, so lighting here doesn't matter; the
	# environment keeps the output exact (linear tonemap, no glow or fog).
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	_add(vp, world_env)

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = SpriteBaker.WORLD_H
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


## The shared body material. Keeps an existing one (and any edits to it),
## only filling in the texture and tint groups.
static func _body_material(meshes: Array[Mesh], report: PackedStringArray) -> Material:
	var m: ShaderMaterial
	if ResourceLoader.exists(BODY_MATERIAL_PATH):
		m = load(BODY_MATERIAL_PATH) as ShaderMaterial
	if m == null:
		m = ShaderMaterial.new()
		m.shader = load(BODY_SHADER)
	var textures := texture_paths()
	if not textures.is_empty():
		m.set_shader_parameter("albedo_texture", load(textures[0]))
		report.append("%s -> %s" % [textures[0].get_file(), BODY_MATERIAL_PATH])
	var groups := _find_tint_groups(textures, meshes) if textures.size() > 1 else []
	_apply_tint_groups(m, groups, textures, report)
	DirAccess.make_dir_recursive_absolute(BODY_MATERIAL_PATH.get_base_dir())
	ResourceSaver.save(m, BODY_MATERIAL_PATH)
	return load(BODY_MATERIAL_PATH)


## Finds flat colour areas the models use whose colour changes between the
## textures. Areas that only get lighter or darker (the skin, in the biker
## textures) are skipped. Returns up to TINT_MAX_GROUPS groups, biggest
## first, each {"colors": one sRGB Color per texture, "area": share of the
## models' surface}.
static func _find_tint_groups(paths: PackedStringArray, meshes: Array[Mesh]) -> Array:
	var tex := _load_textures(paths)
	if tex.is_empty():
		return []
	var area := {}
	var colors := {}
	var total := 0.0
	for mesh in meshes:
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			if uvs.is_empty():
				continue
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			for t in range(0, indices.size() - 2, 3):
				var i0 := indices[t]
				var i1 := indices[t + 1]
				var i2 := indices[t + 2]
				var a := (verts[i1] - verts[i0]).cross(verts[i2] - verts[i0]).length() * 0.5
				total += a
				var uv := (uvs[i0] + uvs[i1] + uvs[i2]) / 3.0
				var cols := _texel_colors(tex, uv)
				if not _is_tint_candidate(cols):
					continue
				var key := _colors_key(cols)
				area[key] = area.get(key, 0.0) + a
				colors[key] = cols
	var keys := area.keys()
	keys.sort_custom(func(x, y): return area[x] > area[y])
	var out := []
	for key in keys:
		if out.size() == TINT_MAX_GROUPS or area[key] < total * TINT_MIN_AREA:
			break
		out.append({"colors": colors[key], "area": area[key] / total})
	return out


static func _apply_tint_groups(m: ShaderMaterial, groups: Array, paths: PackedStringArray, report: PackedStringArray) -> void:
	var base := PackedVector3Array()
	base.resize(TINT_MAX_GROUPS)
	var palette := PackedVector3Array()
	palette.resize(TINT_MAX_GROUPS * TINT_MAX_COLORS)
	var counts := PackedFloat32Array()
	counts.resize(TINT_MAX_GROUPS)
	for g in groups.size():
		var cols: Array = groups[g].colors
		var b: Color = cols[0].srgb_to_linear()
		base[g] = Vector3(b.r, b.g, b.b)
		var unique: Array[Color] = []
		for c: Color in cols:
			var dup := false
			for u in unique:
				if _color_close(u, c):
					dup = true
			if not dup and unique.size() < TINT_MAX_COLORS:
				unique.append(c)
		for k in unique.size():
			var l := unique[k].srgb_to_linear()
			palette[g * TINT_MAX_COLORS + k] = Vector3(l.r, l.g, l.b)
		counts[g] = unique.size()
		report.append("tint group %d: %.0f%% of the body, colours %s" % [
			g + 1, groups[g].area * 100.0, ", ".join(unique.map(func(c): return "#" + c.to_html(false)))])
	m.set_shader_parameter("tint_group_count", groups.size())
	m.set_shader_parameter("tint_base", base)
	m.set_shader_parameter("tint_colors", palette)
	m.set_shader_parameter("tint_color_count", counts)
	if not groups.is_empty():
		m.set_shader_parameter("tint_ids", _build_tint_ids(groups, _load_textures(paths)))
	if groups.is_empty():
		report.append("no tint groups (add recoloured copies of the texture to find some)")


## Low-resolution map of where each group's colour is in the texture. A
## cell is marked if any texel in it matches; the shader's colour check
## trims the edges back to the exact texels.
static func _build_tint_ids(groups: Array, tex: Dictionary) -> Texture2D:
	var w: int = tex.width
	var h: int = tex.height
	var ids := Image.create(TINT_IDS_SIZE, TINT_IDS_SIZE, false, Image.FORMAT_L8)
	var data: Array = tex.data
	var base_data: PackedByteArray = data[0]
	var bases: Array[PackedInt32Array] = []
	for g in groups:
		var c: Color = g.colors[0]
		bases.append(PackedInt32Array([c.r8, c.g8, c.b8]))
	for y in h:
		var cy := y * TINT_IDS_SIZE / h
		for x in w:
			var o := (y * w + x) * 3
			var r := base_data[o]
			var gg := base_data[o + 1]
			var b := base_data[o + 2]
			for gi in groups.size():
				var bc := bases[gi]
				if absi(r - bc[0]) + absi(gg - bc[1]) + absi(b - bc[2]) > 12:
					continue
				var all_match := true
				for k in range(1, data.size()):
					var c: Color = groups[gi].colors[k]
					var d: PackedByteArray = data[k]
					if absi(d[o] - c.r8) + absi(d[o + 1] - c.g8) + absi(d[o + 2] - c.b8) > 12:
						all_match = false
						break
				if all_match:
					ids.set_pixel(x * TINT_IDS_SIZE / w, cy, Color8(gi + 1, 0, 0))
					break
	DirAccess.make_dir_recursive_absolute(TINT_IDS_PATH.get_base_dir())
	ResourceSaver.save(ImageTexture.create_from_image(ids), TINT_IDS_PATH)
	return load(TINT_IDS_PATH)


## {"width", "height", "data": one RGB8 PackedByteArray per texture}, or
## {} if the textures can't be read or differ in size.
static func _load_textures(paths: PackedStringArray) -> Dictionary:
	var data := []
	var size := Vector2i.ZERO
	for p in paths:
		var img := Image.load_from_file(ProjectSettings.globalize_path(p))
		if img == null:
			return {}
		img.convert(Image.FORMAT_RGB8)
		if size == Vector2i.ZERO:
			size = img.get_size()
		elif img.get_size() != size:
			push_warning("ZombieImporter: %s is a different size from the first texture; skipping tint groups." % p)
			return {}
		data.append(img.get_data())
	return {"width": size.x, "height": size.y, "data": data}


static func _texel_colors(tex: Dictionary, uv: Vector2) -> Array:
	var w: int = tex.width
	var h: int = tex.height
	var x := clampi(int(fposmod(uv.x, 1.0) * w), 0, w - 1)
	var y := clampi(int(fposmod(uv.y, 1.0) * h), 0, h - 1)
	var o := (y * w + x) * 3
	var out := []
	for d: PackedByteArray in tex.data:
		out.append(Color8(d[o], d[o + 1], d[o + 2]))
	return out


## True if some texture changes this colour's hue, not just its brightness.
static func _is_tint_candidate(cols: Array) -> bool:
	var b: Color = cols[0]
	for k in range(1, cols.size()):
		var c: Color = cols[k]
		if _color_close(b, c):
			continue
		var rr := (c.r + 0.02) / (b.r + 0.02)
		var rg := (c.g + 0.02) / (b.g + 0.02)
		var rb := (c.b + 0.02) / (b.b + 0.02)
		if maxf(rr, maxf(rg, rb)) - minf(rr, minf(rg, rb)) > 0.12:
			return true
	return false


static func _color_close(a: Color, b: Color) -> bool:
	return absi(a.r8 - b.r8) + absi(a.g8 - b.g8) + absi(a.b8 - b.b8) <= 12


static func _colors_key(cols: Array) -> String:
	var parts := PackedStringArray()
	for c: Color in cols:
		parts.append("%d,%d,%d" % [c.r8 >> 3, c.g8 >> 3, c.b8 >> 3])
	return "|".join(parts)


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
