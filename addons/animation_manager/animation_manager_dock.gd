@tool
extends EditorDock
## The Animation Manager panel. Three columns:
##   Clips    every extracted clip (the clips folder in Project Settings > Animation Manager), with its type,
##            loop and hit time. Click one to edit all its tags in the
##            Inspector; type and loop can be changed right in the list.
##   Extract  pick an imported model (FBX, GLB, Blend, scene), see the
##            animations inside, tick the ones to keep, name and type them,
##            and extract them into clips.
##   Assign   pick a scene with a rig, see what it already has, tick clips
##            and assign them: they are retargeted to its skeleton and stored
##            in the scene's "tagged" animation library.

const SOURCE_FILTERS: Array[String] = ["*.fbx ; FBX", "*.glb, *.gltf ; glTF", "*.blend ; Blender", "*.tscn, *.scn ; Scene"]
const SCENE_FILTERS: Array[String] = ["*.tscn, *.scn ; Scene", "*.fbx, *.glb, *.gltf, *.blend ; Imported model"]

var _nodClipTree: Tree
var _nodTypeFilter: OptionButton
var _nodSourcePath: LineEdit
var _nodSourceMap: EditorResourcePicker
var _nodSourceInfo: Label
var _nodSourceTree: Tree
var _nodExtractStatus: Label
var _nodTargetPath: LineEdit
var _nodTargetMap: EditorResourcePicker
var _nodTargetInfo: Label
var _nodAssignedTree: Tree
var _nodAssignTree: Tree
var _nodAssignStatus: Label
var _nodFileDialog: EditorFileDialog

## The model being looked at (an instance, freed when another is picked).
var _nodSource: Node
var _strDialogFor := ""


func _init() -> void:
	title = "Animation Manager"
	default_slot = EditorDock.DOCK_SLOT_BOTTOM
	available_layouts = EditorDock.DOCK_LAYOUT_HORIZONTAL | EditorDock.DOCK_LAYOUT_FLOATING
	custom_minimum_size = Vector2(0, 260)
	var nodColumns := HSplitContainer.new()
	nodColumns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(nodColumns)
	var nodClips := _build_clips()
	nodClips.size_flags_horizontal = Control.SIZE_FILL
	nodClips.custom_minimum_size.x = 380
	nodColumns.add_child(nodClips)
	var nodRight := HSplitContainer.new()
	nodRight.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodColumns.add_child(nodRight)
	nodRight.add_child(_build_extract())
	nodRight.add_child(_build_assign())
	_nodFileDialog = EditorFileDialog.new()
	_nodFileDialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_nodFileDialog.access = EditorFileDialog.ACCESS_RESOURCES
	_nodFileDialog.file_selected.connect(_on_file_chosen)
	add_child(_nodFileDialog)


func _ready() -> void:
	refresh_clips()


func _exit_tree() -> void:
	_free_source()


# --- layout ------------------------------------------------------------------------

func _column(strTitle: String) -> VBoxContainer:
	var nodBox := VBoxContainer.new()
	nodBox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodBox.custom_minimum_size.x = 280
	var nodTitle := Label.new()
	nodTitle.text = strTitle
	nodTitle.add_theme_font_size_override("font_size", 15)
	nodBox.add_child(nodTitle)
	return nodBox


func _tree(strTitleArray: Array, intExpand: int) -> Tree:
	var nodTree := Tree.new()
	nodTree.columns = strTitleArray.size()
	nodTree.column_titles_visible = true
	nodTree.hide_root = true
	nodTree.select_mode = Tree.SELECT_ROW
	nodTree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nodTree.custom_minimum_size.y = 120
	for intColumn in strTitleArray.size():
		nodTree.set_column_title(intColumn, strTitleArray[intColumn])
		nodTree.set_column_expand(intColumn, intColumn == intExpand)
		if intColumn != intExpand:
			nodTree.set_column_custom_minimum_width(intColumn, 64)
	return nodTree


func _path_row(nodBox: Control, strPlaceholder: String, strFor: String, strUseText: String, cllUse: Callable) -> LineEdit:
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	var nodEdit := LineEdit.new()
	nodEdit.placeholder_text = strPlaceholder
	nodEdit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodRow.add_child(nodEdit)
	var nodBrowse := Button.new()
	nodBrowse.text = "Browse..."
	nodBrowse.pressed.connect(_browse.bind(strFor))
	nodRow.add_child(nodBrowse)
	var nodUse := Button.new()
	nodUse.text = strUseText
	nodUse.pressed.connect(cllUse)
	nodRow.add_child(nodUse)
	return nodEdit


func _map_row(nodBox: Control, cllMake: Callable) -> EditorResourcePicker:
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	var nodLabel := Label.new()
	nodLabel.text = "Bone map"
	nodLabel.tooltip_text = "Optional. Empty = bones matched by name (Mixamo, Synty, Unreal and Godot humanoid names)."
	nodRow.add_child(nodLabel)
	var nodPicker := EditorResourcePicker.new()
	nodPicker.base_type = "BoneMap"
	nodPicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodRow.add_child(nodPicker)
	var nodMake := Button.new()
	nodMake.text = "Save auto map"
	nodMake.tooltip_text = "Save the bone matches found by name as a BoneMap you can fix by hand in the Inspector."
	nodMake.pressed.connect(cllMake)
	nodRow.add_child(nodMake)
	return nodPicker


func _info_label(nodBox: Control) -> Label:
	var nodLabel := Label.new()
	nodLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nodLabel.modulate = Color(1, 1, 1, 0.75)
	nodBox.add_child(nodLabel)
	return nodLabel


func _build_clips() -> Control:
	var nodBox := _column("Clips")
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	_nodTypeFilter = OptionButton.new()
	_nodTypeFilter.add_item("All types")
	for strType in AnimationManagerSettings.types():
		_nodTypeFilter.add_item(strType)
	_nodTypeFilter.item_selected.connect(func(_intIndex: int) -> void: refresh_clips())
	nodRow.add_child(_nodTypeFilter)
	var nodRefresh := Button.new()
	nodRefresh.text = "Refresh"
	nodRefresh.pressed.connect(refresh_clips)
	nodRow.add_child(nodRefresh)
	_nodClipTree = _tree(["Clip", "Type", "Length", "Loop", "Hit", "Speed"], 0)
	_nodClipTree.item_selected.connect(_on_clip_selected)
	_nodClipTree.item_edited.connect(_on_clip_edited)
	nodBox.add_child(_nodClipTree)
	var nodHint := _info_label(nodBox)
	nodHint.text = "Click a clip to edit its tags in the Inspector (hit time, root motion, speed). Assign it again to update a rig."
	return nodBox


func _build_extract() -> Control:
	var nodBox := _column("Extract from a model")
	_nodSourcePath = _path_row(nodBox, "res://animations/source/walk.fbx", "source", "Use selected", _use_selected_source)
	_nodSourcePath.text_submitted.connect(func(strPath: String) -> void: load_source(strPath))
	_nodSourceMap = _map_row(nodBox, _save_source_map)
	_nodSourceMap.resource_changed.connect(func(_resMap: Resource) -> void: load_source(_nodSourcePath.text))
	_nodSourceInfo = _info_label(nodBox)
	_nodSourceInfo.text = "Pick an FBX (Mixamo \"without skin\" is fine) to see the animations inside."
	_nodSourceTree = _tree(["Keep", "Animation", "Clip name", "Type", "Length", "Bones"], 1)
	nodBox.add_child(_nodSourceTree)
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	var nodExtract := Button.new()
	nodExtract.text = "Extract ticked"
	nodExtract.pressed.connect(_extract_ticked)
	nodRow.add_child(nodExtract)
	_nodExtractStatus = _info_label(nodRow)
	_nodExtractStatus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return nodBox


func _build_assign() -> Control:
	var nodBox := _column("Assign to a rig")
	_nodTargetPath = _path_row(nodBox, "res://player/player.tscn", "target", "Use open scene", _use_open_scene)
	_nodTargetPath.text_submitted.connect(func(strPath: String) -> void: load_target(strPath))
	_nodTargetMap = _map_row(nodBox, _save_target_map)
	_nodTargetMap.resource_changed.connect(func(_resMap: Resource) -> void: load_target(_nodTargetPath.text))
	_nodTargetInfo = _info_label(nodBox)
	_nodTargetInfo.text = "Pick a scene with a rig (the player, a zombie) to put clips on."
	var nodSplit := HBoxContainer.new()
	nodSplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nodBox.add_child(nodSplit)
	_nodAssignedTree = _tree(["On this rig", "Type", "Length"], 0)
	_nodAssignedTree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodSplit.add_child(_nodAssignedTree)
	_nodAssignTree = _tree(["Add", "Clip", "Type"], 1)
	_nodAssignTree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodSplit.add_child(_nodAssignTree)
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	var nodAssign := Button.new()
	nodAssign.text = "Assign ticked"
	nodAssign.pressed.connect(_assign_ticked)
	nodRow.add_child(nodAssign)
	_nodAssignStatus = _info_label(nodRow)
	_nodAssignStatus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return nodBox


# --- clips ---------------------------------------------------------------------------

func refresh_clips() -> void:
	if _nodClipTree == null:
		return
	_nodClipTree.clear()
	var objRoot := _nodClipTree.create_item()
	var strFilter := "" if _nodTypeFilter.selected <= 0 else AnimationManagerSettings.types()[_nodTypeFilter.selected - 1]
	var resClipArray := ClipExtractor.saved_clips()
	for resClip in resClipArray:
		if strFilter != "" and resClip.strType != strFilter:
			continue
		var objItem := _nodClipTree.create_item(objRoot)
		objItem.set_text(0, resClip.strClipName)
		objItem.set_tooltip_text(0, "%s\nfrom %s (%s)" % [resClip.resource_path, resClip.strSourcePath, resClip.strSourceAnimation])
		objItem.set_metadata(0, resClip)
		objItem.set_cell_mode(1, TreeItem.CELL_MODE_RANGE)
		objItem.set_text(1, ",".join(AnimationManagerSettings.types()))
		objItem.set_range(1, maxi(AnimationManagerSettings.types().find(resClip.strType), 0))
		objItem.set_editable(1, true)
		objItem.set_text(2, "%.2f s" % resClip.fltLength)
		objItem.set_cell_mode(3, TreeItem.CELL_MODE_CHECK)
		objItem.set_checked(3, resClip.bolLoop)
		objItem.set_editable(3, true)
		objItem.set_text(4, "%.2f s" % resClip.fltHitTime if resClip.fltHitTime >= 0.0 else "")
		objItem.set_text(5, "%.1f m/s" % resClip.fltMoveSpeed if resClip.fltMoveSpeed > 0.0 else "")
	_refresh_assign_list(resClipArray)


func _on_clip_selected() -> void:
	var objItem := _nodClipTree.get_selected()
	if objItem and objItem.get_metadata(0) is HumanoidClip:
		EditorInterface.edit_resource(objItem.get_metadata(0))


func _on_clip_edited() -> void:
	var objItem := _nodClipTree.get_edited()
	var resClip := objItem.get_metadata(0) as HumanoidClip
	if resClip == null:
		return
	match _nodClipTree.get_edited_column():
		1:
			resClip.strType = AnimationManagerSettings.types()[int(objItem.get_range(1))]
			if resClip.strType == "attack" and resClip.fltHitTime < 0.0:
				resClip.fltHitTime = resClip.fltLength * 0.4
		3:
			resClip.bolLoop = objItem.is_checked(3)
	ResourceSaver.save(resClip)
	refresh_clips.call_deferred()


# --- extract ------------------------------------------------------------------------

func load_source(strPath: String) -> void:
	_free_source()
	_nodSourcePath.text = strPath
	_nodSourceTree.clear()
	if strPath == "" or not ResourceLoader.exists(strPath):
		_nodSourceInfo.text = "No such file: " + strPath
		return
	_nodSource = ClipExtractor.instantiate(strPath)
	if _nodSource == null:
		_nodSourceInfo.text = "Couldn't open %s as a scene." % strPath
		return
	var dicAnimArray := ClipExtractor.list_animations(_nodSource)
	var nodSkeleton := ClipBaker.find_skeleton(_nodSource, _nodSourceMap.edited_resource as BoneMap)
	if nodSkeleton == null:
		_nodSourceInfo.text = "%s has no skeleton." % strPath.get_file()
		return
	var objRig := HumanoidRig.new(nodSkeleton, _nodSourceMap.edited_resource as BoneMap, HumanoidRig.metres_per_unit(nodSkeleton, _nodSource))
	var strMissingArray := objRig.missing_core()
	_nodSourceInfo.text = "%d animations. Skeleton %s: %d of %d bones matched as humanoid%s%s." % [
			dicAnimArray.size(), nodSkeleton.name, objRig.dicProfileToBone.size(), nodSkeleton.get_bone_count(),
			", scale x%s fixed" % snappedf(objRig.fltMetresPerUnit, 0.001) if not is_equal_approx(objRig.fltMetresPerUnit, 1.0) else "",
			"; missing " + ", ".join(strMissingArray) if not strMissingArray.is_empty() else ""]
	var objRoot := _nodSourceTree.create_item()
	for dicAnim in dicAnimArray:
		var objItem := _nodSourceTree.create_item(objRoot)
		var bolUseful: bool = dicAnim.bone_tracks > 2 and dicAnim.length > 0.1
		objItem.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		objItem.set_checked(0, bolUseful)
		objItem.set_editable(0, true)
		objItem.set_text(1, dicAnim.name)
		objItem.set_metadata(1, dicAnim)
		var strName := ClipExtractor.clip_name(dicAnim.name, strPath, dicAnimArray.size())
		objItem.set_text(2, strName)
		objItem.set_editable(2, true)
		objItem.set_cell_mode(3, TreeItem.CELL_MODE_RANGE)
		objItem.set_text(3, ",".join(AnimationManagerSettings.types()))
		objItem.set_range(3, maxi(AnimationManagerSettings.types().find(HumanoidClip.guess_type(strName + " " + String(dicAnim.name))), 0))
		objItem.set_editable(3, true)
		objItem.set_text(4, "%.2f s" % dicAnim.length)
		objItem.set_text(5, str(dicAnim.bone_tracks))
		if not bolUseful:
			objItem.set_tooltip_text(1, "Very short or almost no bone tracks: probably not a real animation.")


func _extract_ticked() -> void:
	if _nodSource == null:
		_nodExtractStatus.text = "Pick a model first."
		return
	var strDoneArray := PackedStringArray()
	var strProblemArray := PackedStringArray()
	var objItem := _nodSourceTree.get_root().get_first_child() if _nodSourceTree.get_root() else null
	while objItem:
		if objItem.is_checked(0):
			var dicAnim: Dictionary = objItem.get_metadata(1)
			var dicReport := {}
			var strPath := ClipExtractor.extract_to_file(dicAnim.player, dicAnim.name, objItem.get_text(2).strip_edges(),
					AnimationManagerSettings.types()[int(objItem.get_range(3))], _nodSourcePath.text,
					_nodSourceMap.edited_resource as BoneMap, dicReport)
			if strPath == "":
				strProblemArray.append("%s: %s" % [dicAnim.name, dicReport.get("error", "failed")])
			else:
				strDoneArray.append(objItem.get_text(2) + (" (kept its tags)" if dicReport.get("kept_tags", false) else ""))
		objItem = objItem.get_next()
	_nodExtractStatus.text = ("Extracted: " + ", ".join(strDoneArray) if not strDoneArray.is_empty() else "Nothing ticked.") \
			+ ("\n" + "\n".join(strProblemArray) if not strProblemArray.is_empty() else "")
	EditorInterface.get_resource_filesystem().scan()
	refresh_clips()


func _use_selected_source() -> void:
	var strPathArray := EditorInterface.get_selected_paths()
	if not strPathArray.is_empty():
		load_source(strPathArray[0])


func _save_source_map() -> void:
	if _nodSource == null:
		return
	var nodSkeleton := ClipBaker.find_skeleton(_nodSource)
	if nodSkeleton:
		_nodSourceMap.edited_resource = _save_map(HumanoidRig.new(nodSkeleton), _nodSourcePath.text)


func _free_source() -> void:
	if is_instance_valid(_nodSource):
		_nodSource.free()
	_nodSource = null


# --- assign --------------------------------------------------------------------------

func load_target(strPath: String) -> void:
	_nodTargetPath.text = strPath
	_nodAssignedTree.clear()
	var nodRoot := _target_root(strPath)
	if nodRoot == null:
		_nodTargetInfo.text = "No such scene: " + strPath
		return
	var nodSkeleton := ClipBaker.find_skeleton(nodRoot, _nodTargetMap.edited_resource as BoneMap)
	if nodSkeleton == null:
		_nodTargetInfo.text = "%s has no skeleton." % strPath.get_file()
	else:
		var objRig := HumanoidRig.new(nodSkeleton, _nodTargetMap.edited_resource as BoneMap)
		var nodPlayer := ClipBaker.find_player(nodRoot)
		var strMissingArray := objRig.missing_core()
		_nodTargetInfo.text = "Skeleton %s: %d of %d bones matched%s. %s" % [
				nodRoot.get_path_to(nodSkeleton), objRig.dicProfileToBone.size(), nodSkeleton.get_bone_count(),
				"; missing " + ", ".join(strMissingArray) if not strMissingArray.is_empty() else "",
				"Clips go in its AnimationPlayer \"%s\"." % nodPlayer.name if nodPlayer
				else "It has no AnimationPlayer of its own: one called \"%s\" will be added." % ClipBaker.PLAYER_NAME]
		var objRoot := _nodAssignedTree.create_item()
		for dicAnim in ClipBaker.list_assigned(nodRoot):
			var objItem := _nodAssignedTree.create_item(objRoot)
			objItem.set_text(0, dicAnim.name)
			objItem.set_text(1, dicAnim.type)
			objItem.set_text(2, "%.2f s" % dicAnim.length)
	if nodRoot != EditorInterface.get_edited_scene_root():
		nodRoot.free()


func _refresh_assign_list(resClipArray: Array[HumanoidClip]) -> void:
	var dicTicked := {}
	if _nodAssignTree.get_root():
		var objOld := _nodAssignTree.get_root().get_first_child()
		while objOld:
			dicTicked[objOld.get_text(1)] = objOld.is_checked(0)
			objOld = objOld.get_next()
	_nodAssignTree.clear()
	var objRoot := _nodAssignTree.create_item()
	for resClip in resClipArray:
		var objItem := _nodAssignTree.create_item(objRoot)
		objItem.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		objItem.set_checked(0, dicTicked.get(resClip.strClipName, false))
		objItem.set_editable(0, true)
		objItem.set_text(1, resClip.strClipName)
		objItem.set_metadata(1, resClip)
		objItem.set_text(2, resClip.strType)


func _assign_ticked() -> void:
	var strPath := _nodTargetPath.text.strip_edges()
	var resClipArray: Array = []
	var objItem := _nodAssignTree.get_root().get_first_child() if _nodAssignTree.get_root() else null
	while objItem:
		if objItem.is_checked(0):
			resClipArray.append(objItem.get_metadata(1))
		objItem = objItem.get_next()
	if resClipArray.is_empty():
		_nodAssignStatus.text = "Tick some clips first."
		return
	var nodRoot := _target_root(strPath)
	if nodRoot == null:
		_nodAssignStatus.text = "Pick a scene first."
		return
	var bolLive := nodRoot == EditorInterface.get_edited_scene_root()
	var dicReport := {}
	var bolOk := ClipBaker.assign(nodRoot, resClipArray, _nodTargetMap.edited_resource as BoneMap, ClipBaker.library_path_for(strPath), dicReport)
	if bolOk and dicReport.player_added:
		if bolLive:
			EditorInterface.mark_scene_as_unsaved()
		else:
			var resPacked := PackedScene.new()
			resPacked.pack(nodRoot)
			ResourceSaver.save(resPacked, strPath)
			if strPath in EditorInterface.get_open_scenes():
				EditorInterface.reload_scene_from_path(strPath)
	if not bolLive:
		nodRoot.free()
	if bolOk:
		_nodAssignStatus.text = "Added %s to %s%s." % [", ".join(dicReport.added), dicReport.library,
				" (save the scene to keep the new AnimationPlayer)" if bolLive and dicReport.player_added else ""]
	else:
		_nodAssignStatus.text = "Couldn't assign: " + str(dicReport.get("error", "?"))
	EditorInterface.get_resource_filesystem().scan()
	load_target(strPath)


## The scene to assign to: the open one if it's that file, else a fresh
## instance (which the caller frees).
func _target_root(strPath: String) -> Node:
	var nodEdited := EditorInterface.get_edited_scene_root()
	if nodEdited and nodEdited.scene_file_path == strPath:
		return nodEdited
	if strPath == "" or not ResourceLoader.exists(strPath):
		return null
	var resScene := ResourceLoader.load(strPath, "PackedScene") as PackedScene
	return resScene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) if resScene else null


func _use_open_scene() -> void:
	var nodEdited := EditorInterface.get_edited_scene_root()
	if nodEdited:
		load_target(nodEdited.scene_file_path)


func _save_target_map() -> void:
	var strPath := _nodTargetPath.text
	var nodRoot := _target_root(strPath)
	if nodRoot == null:
		return
	var nodSkeleton := ClipBaker.find_skeleton(nodRoot)
	if nodSkeleton:
		_nodTargetMap.edited_resource = _save_map(HumanoidRig.new(nodSkeleton), strPath)
	if nodRoot != EditorInterface.get_edited_scene_root():
		nodRoot.free()


func _save_map(objRig: HumanoidRig, strFor: String) -> BoneMap:
	DirAccess.make_dir_recursive_absolute(AnimationManagerSettings.bone_maps_dir())
	var strPath := AnimationManagerSettings.bone_maps_dir().path_join(strFor.get_file().get_basename() + "_bone_map.tres")
	var resMap := objRig.to_bone_map()
	ResourceSaver.save(resMap, strPath)
	EditorInterface.get_resource_filesystem().scan()
	resMap = load(strPath) as BoneMap
	EditorInterface.edit_resource(resMap)
	return resMap


# --- file dialog --------------------------------------------------------------------

func _browse(strFor: String) -> void:
	_strDialogFor = strFor
	_nodFileDialog.filters = PackedStringArray(SOURCE_FILTERS if strFor == "source" else SCENE_FILTERS)
	_nodFileDialog.title = "Pick a model with animations" if strFor == "source" else "Pick a scene with a rig"
	_nodFileDialog.popup_file_dialog()


func _on_file_chosen(strPath: String) -> void:
	if _strDialogFor == "source":
		load_source(strPath)
	else:
		load_target(strPath)
