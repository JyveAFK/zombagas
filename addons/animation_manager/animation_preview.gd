@tool
class_name AnimationPreview
extends VBoxContainer
## A small 3D view in the Animation Manager that plays one animation of a
## model or scene on a loop, so you can see what a row is before
## extracting, deleting or assigning it.
##
## The model is a fresh instance of the file (never the scene you're
## editing). Its AnimationPlayer is stepped by hand each frame, so it plays
## in the editor without touching the file. A rig with no meshes (a Mixamo
## "without skin" download, or a base scene whose mesh is set in game) is
## drawn as a stick figure from its bones.
## Meshes are drawn in plain clay, since the preview is only about the
## motion (and some game materials, like the zombies' fading shader, draw
## nothing outside the game).

## The library clip being shown (when one is), for "Set hit here".
signal hit_time_set(resClip: HumanoidClip, fltTime: float)

const BACKGROUND := Color(0.17, 0.18, 0.21)
const BONE_COLOUR := Color(1.0, 0.75, 0.3)
const CLAY_COLOUR := Color(0.72, 0.7, 0.66)

var _nodViewport: SubViewport
var _nodCamera: Camera3D
var _nodHolder: Node3D
var _nodBones: MeshInstance3D
var _nodLabel: Label
var _nodPlayButton: Button
var _nodModel: Node
var _nodPlayer: AnimationPlayer
var _nodSkeleton: Skeleton3D
var _strAnimation := ""
var _strShownPath := ""
var _fltTime := 0.0
var _fltLength := 1.0
var _bolPlaying := true
var _bolDrawBones := false
var _fltHeight := 2.0
var _resClay: StandardMaterial3D
var _nodScrub: HSlider
var _nodHitButton: Button
var _nodTimeLabel: Label
var _resClip: HumanoidClip
var _bolScrubbing := false
var _bolFramed := false


func _init() -> void:
	custom_minimum_size = Vector2(200, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var nodTitle := Label.new()
	nodTitle.text = "Preview"
	nodTitle.add_theme_font_size_override("font_size", 15)
	add_child(nodTitle)
	var nodContainer := SubViewportContainer.new()
	nodContainer.stretch = true
	nodContainer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nodContainer.custom_minimum_size = Vector2(200, 160)
	add_child(nodContainer)
	_nodViewport = SubViewport.new()
	_nodViewport.own_world_3d = true
	_nodViewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	nodContainer.add_child(_nodViewport)
	var nodEnvironment := WorldEnvironment.new()
	nodEnvironment.environment = Environment.new()
	nodEnvironment.environment.background_mode = Environment.BG_COLOR
	nodEnvironment.environment.background_color = BACKGROUND
	nodEnvironment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	nodEnvironment.environment.ambient_light_color = Color(0.55, 0.57, 0.62)
	_nodViewport.add_child(nodEnvironment)
	var nodSun := DirectionalLight3D.new()
	nodSun.rotation = Vector3(-0.8, 0.5, 0.0)
	_nodViewport.add_child(nodSun)
	_nodCamera = Camera3D.new()
	_nodCamera.fov = 40.0
	_nodCamera.current = true
	_nodViewport.add_child(_nodCamera)
	_nodHolder = Node3D.new()
	_nodViewport.add_child(_nodHolder)
	_nodBones = MeshInstance3D.new()
	_nodBones.mesh = ImmediateMesh.new()
	var resBoneMaterial := StandardMaterial3D.new()
	resBoneMaterial.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	resBoneMaterial.albedo_color = BONE_COLOUR
	resBoneMaterial.no_depth_test = true
	_nodBones.material_override = resBoneMaterial
	_nodViewport.add_child(_nodBones)
	var nodScrubRow := HBoxContainer.new()
	add_child(nodScrubRow)
	_nodScrub = HSlider.new()
	_nodScrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nodScrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_nodScrub.step = 0.0
	_nodScrub.tooltip_text = "Drag to scrub through the animation (it pauses)."
	_nodScrub.value_changed.connect(_on_scrub)
	nodScrubRow.add_child(_nodScrub)
	_nodTimeLabel = Label.new()
	_nodTimeLabel.custom_minimum_size.x = 52
	nodScrubRow.add_child(_nodTimeLabel)
	var nodRow := HBoxContainer.new()
	add_child(nodRow)
	_nodPlayButton = Button.new()
	_nodPlayButton.text = "Pause"
	_nodPlayButton.pressed.connect(func() -> void:
		_bolPlaying = not _bolPlaying
		_nodPlayButton.text = "Pause" if _bolPlaying else "Play")
	nodRow.add_child(_nodPlayButton)
	_nodHitButton = Button.new()
	_nodHitButton.text = "Set hit here"
	_nodHitButton.tooltip_text = "Save this moment as the clip's hit time (when the attack connects)."
	_nodHitButton.visible = false
	_nodHitButton.pressed.connect(func() -> void:
		if _resClip:
			hit_time_set.emit(_resClip, _fltTime))
	nodRow.add_child(_nodHitButton)
	_nodLabel = Label.new()
	_nodLabel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nodLabel.clip_text = true
	_nodLabel.text = "Select an animation to see it here."
	nodRow.add_child(_nodLabel)


func _exit_tree() -> void:
	clear()


## Play a library clip (from its source model), with "Set hit here".
func show_clip(resClip: HumanoidClip) -> void:
	show_animation(resClip.strSourcePath, resClip.strSourceAnimation)
	if _nodPlayer:
		_resClip = resClip
		_nodHitButton.visible = true


## Play strAnimation from the model or scene at strPath.
func show_animation(strPath: String, strAnimation: String) -> void:
	_resClip = null
	_nodHitButton.visible = false
	if strPath == "" or not ResourceLoader.exists(strPath):
		clear()
		_nodLabel.text = "Can't preview: %s isn't there." % strPath
		return
	if strPath != _strShownPath or not is_instance_valid(_nodModel):
		clear()
		var resScene := ResourceLoader.load(strPath, "PackedScene") as PackedScene
		_nodModel = resScene.instantiate() if resScene else null
		if _nodModel == null:
			_nodLabel.text = "Can't open %s." % strPath.get_file()
			return
		_strShownPath = strPath
		_nodHolder.add_child(_nodModel)
		_nodSkeleton = ClipBaker.find_skeleton(_nodModel)
		var nodMeshArray := _nodModel.find_children("*", "MeshInstance3D", true, false)
		# a rig with nothing to draw (no meshes, or empty ones filled in by
		# game code, like the base zombie) is shown as bones
		_bolDrawBones = nodMeshArray.filter(func(nodMesh: Node) -> bool: return (nodMesh as MeshInstance3D).mesh != null).is_empty()
		if _resClay == null:
			_resClay = StandardMaterial3D.new()
			_resClay.albedo_color = CLAY_COLOUR
			_resClay.roughness = 0.9
		for nodMesh in nodMeshArray:
			(nodMesh as MeshInstance3D).material_override = _resClay
	_nodPlayer = null
	for nodNode in _nodModel.find_children("*", "AnimationPlayer", true, false):
		if (nodNode as AnimationPlayer).has_animation(strAnimation):
			_nodPlayer = nodNode as AnimationPlayer
			break
	if _nodPlayer == null:
		_nodLabel.text = "%s has no animation %s." % [strPath.get_file(), strAnimation]
		return
	_strAnimation = strAnimation
	_nodPlayer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_nodPlayer.assigned_animation = strAnimation
	_fltLength = maxf(_nodPlayer.get_animation(strAnimation).length, 0.01)
	_fltTime = 0.0
	_nodPlayer.seek(0.0, true)
	_bolFramed = false
	_bolScrubbing = true
	_nodScrub.max_value = _fltLength
	_nodScrub.value = 0.0
	_bolScrubbing = false
	_nodLabel.text = "%s  (%.2f s)" % [strAnimation.get_slice("/", strAnimation.get_slice_count("/") - 1), _fltLength]
	_nodLabel.tooltip_text = "%s\n%s" % [strPath, strAnimation]


func clear() -> void:
	if is_instance_valid(_nodModel):
		_nodModel.queue_free()
	_nodModel = null
	_nodPlayer = null
	_nodSkeleton = null
	_strShownPath = ""
	_strAnimation = ""
	_resClip = null
	if _nodHitButton:
		_nodHitButton.visible = false
	if _nodBones:
		(_nodBones.mesh as ImmediateMesh).clear_surfaces()
	if _nodLabel:
		_nodLabel.text = "Select an animation to see it here."


func _process(fltDelta: float) -> void:
	if _nodPlayer == null or not is_instance_valid(_nodPlayer) or not is_visible_in_tree():
		return
	if _bolPlaying:
		_fltTime = fposmod(_fltTime + fltDelta, _fltLength)
		_nodPlayer.seek(_fltTime, true)
		_bolScrubbing = true
		_nodScrub.value = _fltTime
		_bolScrubbing = false
	_nodTimeLabel.text = "%.2f s" % _fltTime
	if not _bolFramed:
		_frame_camera()
		_bolFramed = true
	_follow()
	_draw_bones()


func _on_scrub(fltValue: float) -> void:
	if _bolScrubbing or _nodPlayer == null:
		return
	_bolPlaying = false
	_nodPlayButton.text = "Play"
	_fltTime = clampf(fltValue, 0.0, _fltLength)
	_nodPlayer.seek(_fltTime, true)


## Point the camera at the rig from the front and a little to the side.
func _frame_camera() -> void:
	var objBounds := _bone_bounds()
	_fltHeight = maxf(objBounds.size.y, maxf(objBounds.size.x, objBounds.size.z) * 0.8)
	_fltHeight = maxf(_fltHeight, 0.2)
	_follow()


## Keep the camera on the hips, so clips with root motion stay in view.
func _follow() -> void:
	if _nodSkeleton == null or not _nodSkeleton.is_inside_tree():
		return
	var objBounds := _bone_bounds()
	var vc3Centre := objBounds.get_center()
	var fltDistance := _fltHeight * 0.5 / tan(deg_to_rad(_nodCamera.fov * 0.5)) * 1.25
	# imported humanoids face +Z: look at the front, turned a little
	_nodCamera.global_position = vc3Centre + Vector3(0.45, 0.2, 1.0).normalized() * fltDistance
	_nodCamera.look_at(vc3Centre)


func _bone_bounds() -> AABB:
	var objBounds := AABB()
	if _nodSkeleton == null or not _nodSkeleton.is_inside_tree():
		return objBounds
	var trnSkeleton := _nodSkeleton.global_transform
	var bolFirst := true
	for intBone in _nodSkeleton.get_bone_count():
		if _is_helper(intBone):
			continue
		var vc3Point := trnSkeleton * _nodSkeleton.get_bone_global_pose(intBone).origin
		objBounds = AABB(vc3Point, Vector3.ZERO) if bolFirst else objBounds.expand(vc3Point)
		bolFirst = false
	return objBounds


## IK targets and other helper bones that aren't part of the body.
func _is_helper(intBone: int) -> bool:
	var strName := _nodSkeleton.get_bone_name(intBone).to_lower()
	return strName.begins_with("ik_") or strName.begins_with("ik") and strName.contains("_") or strName.ends_with("_end_end")


func _draw_bones() -> void:
	var resMesh := _nodBones.mesh as ImmediateMesh
	resMesh.clear_surfaces()
	if not _bolDrawBones or _nodSkeleton == null or not _nodSkeleton.is_inside_tree():
		return
	var trnSkeleton := _nodSkeleton.global_transform
	resMesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for intBone in _nodSkeleton.get_bone_count():
		var intParent := _nodSkeleton.get_bone_parent(intBone)
		if intParent == -1 or _is_helper(intBone) or _is_helper(intParent):
			continue
		resMesh.surface_add_vertex(trnSkeleton * _nodSkeleton.get_bone_global_pose(intParent).origin)
		resMesh.surface_add_vertex(trnSkeleton * _nodSkeleton.get_bone_global_pose(intBone).origin)
	resMesh.surface_end()
