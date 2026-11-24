@tool
extends EditorDock
## The Animation Manager panel. Four columns, in working order:
##   Extract  pick an imported model (FBX, GLB, Blend, scene), see the
##            animations inside, tick the ones to keep, name and type them,
##            and extract them into clips.
##   Preview  plays whatever animation is selected in any list.
##   Clips    every extracted clip (the clips folder in Project Settings >
##            Animation Manager), with its type, loop and hit time. Click one
##            to edit all its tags in the Inspector; name, type and loop can
##            be changed right in the list (renaming renames the file).
##            Delete removes the selected clips' files.
##   Assign   pick a scene with a rig, see what it already has, tick clips
##            and assign them: they are retargeted to its skeleton and stored
##            in the scene's "tagged" animation library. Remove takes the
##            selected ones back off. "Bake options" sets the optimizer,
##            immutable-track removal and compression used when assigning.
## Each column has a fold button (left of its title) that shrinks it to a
## thin strip; click the strip to open it again. Which columns are folded is
## remembered per project.

const SOURCE_FILTERS: Array[String] = ["*.fbx ; FBX", "*.glb, *.gltf ; glTF", "*.blend ; Blender", "*.tscn, *.scn ; Scene"]
const SCENE_FILTERS: Array[String] = ["*.tscn, *.scn ; Scene", "*.fbx, *.glb, *.gltf, *.blend ; Imported model"]
## Where folded columns are remembered (editor project metadata).
const FOLD_SECTION := "animation_manager"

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
var _nodConfirm: ConfirmationDialog
var _nodClipStatus: Label
var _nodBakeFold: FoldableContainer
var _nodPreview: AnimationPreview
## What the confirm dialog will do when OK is pressed.
var _cllConfirmed := Callable()
## The foldable column wrappers, in order.
var _nodFoldArray: Array[HBoxContainer] = []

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
	# Extract | Preview | Clips | Assign: import, manage, then assign
	var nodExtract := _build_extract()
	nodExtract.custom_minimum_size.x = 420
	nodColumns.add_child(_foldable(nodExtract, "Extract"))
	var nodMiddle := HSplitContainer.new()
	nodMiddle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodColumns.add_child(nodMiddle)
	_nodPreview = AnimationPreview.new()
	_nodPreview.hit_time_set.connect(_on_hit_time_set)
	nodMiddle.add_child(_foldable(_nodPreview, "Preview"))
	var nodRight := HSplitContainer.new()
	nodRight.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodMiddle.add_child(nodRight)
	var nodClips := _build_clips()
	nodClips.custom_minimum_size.x = 420
	nodRight.add_child(_foldable(nodClips, "Clips"))
	nodRight.add_child(_foldable(_build_assign(), "Assign"))
	_nodFileDialog = EditorFileDialog.new()
	_nodFileDialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_nodFileDialog.access = EditorFileDialog.ACCESS_RESOURCES
	_nodFileDialog.file_selected.connect(_on_file_chosen)
	add_child(_nodFileDialog)
	_nodConfirm = ConfirmationDialog.new()
	_nodConfirm.confirmed.connect(func() -> void:
		if _cllConfirmed.is_valid():
			_cllConfirmed.call()
		_cllConfirmed = Callable())
	add_child(_nodConfirm)


func _ready() -> void:
	refresh_clips()
	var objSettings := EditorInterface.get_editor_settings()
	for nodPanel in _nodFoldArray:
		if bool(objSettings.get_project_metadata(FOLD_SECTION, "folded_" + String(nodPanel.get_meta(&"fold_name")), false)):
			_set_folded(nodPanel, true, false)


func _exit_tree() -> void:
	_free_source()


# --- layout ------------------------------------------------------------------------

## Wraps a column so it can fold sideways to a thin strip: a fold button
## goes in front of its title (the column's first child), and the strip,
## shown while folded, spells strName downwards and opens it again.
func _foldable(nodContent: Control, strName: String) -> HBoxContainer:
	var nodPanel := HBoxContainer.new()
	nodPanel.name = strName + "Fold"
	nodPanel.size_flags_horizontal = nodContent.size_flags_horizontal
	nodPanel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nodPanel.set_meta(&"fold_name", strName)
	nodPanel.set_meta(&"open_flags", nodContent.size_flags_horizontal)
	nodContent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nodStrip := Button.new()
	nodStrip.name = "Strip"
	nodStrip.flat = true
	var strLetterArray := PackedStringArray(["\u25B6"])
	for intLetter in strName.length():
		strLetterArray.append(strName[intLetter])
	nodStrip.text = "\n".join(strLetterArray)
	nodStrip.tooltip_text = "Open the %s column" % strName
	nodStrip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nodStrip.alignment = HORIZONTAL_ALIGNMENT_CENTER
	nodStrip.visible = false
	nodStrip.pressed.connect(_set_folded.bind(nodPanel, false))
	nodPanel.add_child(nodStrip)
	nodPanel.add_child(nodContent)
	# the fold button, in a row with the title
	var nodTitle := nodContent.get_child(0) as Control
	var nodTitleRow := HBoxContainer.new()
	nodContent.add_child(nodTitleRow)
	nodContent.move_child(nodTitleRow, 0)
	var nodFold := Button.new()
	nodFold.flat = true
	nodFold.text = "\u25C0"
	nodFold.tooltip_text = "Fold the %s column away to the side" % strName
	nodFold.pressed.connect(_set_folded.bind(nodPanel, true))
	nodTitleRow.add_child(nodFold)
	nodTitle.reparent(nodTitleRow, false)
	_nodFoldArray.append(nodPanel)
	return nodPanel


## Fold a column to its strip or open it again, and let the columns
## around it take up (or give back) the room.
func _set_folded(nodPanel: HBoxContainer, bolFolded: bool, bolRemember := true) -> void:
	(nodPanel.get_child(0) as Control).visible = bolFolded
	(nodPanel.get_child(1) as Control).visible = not bolFolded
	nodPanel.size_flags_horizontal = Control.SIZE_FILL if bolFolded else int(nodPanel.get_meta(&"open_flags"))
	# the splits above it: they expand if anything in them still does, and
	# their divider goes back to the start so a folded column shrinks right down
	var nodParent := nodPanel.get_parent()
	while nodParent is HSplitContainer:
		var nodSplit := nodParent as HSplitContainer
		var bolExpand := false
		for nodChild in nodSplit.get_children():
			if nodChild is Control and ((nodChild as Control).size_flags_horizontal & Control.SIZE_EXPAND) != 0:
				bolExpand = true
		nodSplit.split_offset = 0
		var nodAbove := nodSplit.get_parent()
		if nodAbove is HSplitContainer:
			nodSplit.size_flags_horizontal = Control.SIZE_EXPAND_FILL if bolExpand else Control.SIZE_FILL
		nodParent = nodAbove
	if bolRemember:
		EditorInterface.get_editor_settings().set_project_metadata(FOLD_SECTION, "folded_" + String(nodPanel.get_meta(&"fold_name")), bolFolded)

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
			nodTree.set_column_custom_minimum_width(intColumn, 60)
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
	nodBrowse.tooltip_text = "Pick a file."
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
	nodLabel.text = "Bone map (if bones missing)"
	nodLabel.tooltip_text = "Clips always use Godot's standard humanoid bones, so no shared map is needed.\nMixamo, Synty, Unreal and Godot bone names are recognised by themselves.\nOnly for a rig with names that aren't: \"Make map\" saves the best guess,\nfix the missing bones in the Inspector, then pick the map here."
	nodRow.add_child(nodLabel)
	var nodPicker := EditorResourcePicker.new()
	nodPicker.base_type = "BoneMap"
	nodPicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodRow.add_child(nodPicker)
	var nodMake := Button.new()
	nodMake.text = "Make map"
	nodMake.tooltip_text = "Save the bone matches found by name as a BoneMap for this rig, to fix by hand in the Inspector and pick here."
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
	var nodDelete := Button.new()
	nodDelete.text = "Delete..."
	nodDelete.tooltip_text = "Delete the selected clips' files (they go to the system trash)."
	nodDelete.pressed.connect(_ask_delete_clips)
	nodRow.add_child(nodDelete)
	_nodClipTree = _tree(["Clip", "Type", "Length", "Loop", "Hit", "Speed"], 0)
	_nodClipTree.select_mode = Tree.SELECT_MULTI
	_nodClipTree.multi_selected.connect(_on_clip_selected)
	_nodClipTree.item_edited.connect(_on_clip_edited)
	nodBox.add_child(_nodClipTree)
	_nodClipStatus = _info_label(nodBox)
	_nodClipStatus.text = "Click a clip to preview it and edit its tags in the Inspector. Double-click a name to rename it (the file too). For attacks, pause the preview where the hit lands and press Set hit here. Assign again to update a rig."
	return nodBox


func _build_extract() -> Control:
	var nodBox := _column("Extract from a model")
	_nodSourcePath = _path_row(nodBox, "res://animations/source/walk.fbx", "source", "Selected", _use_selected_source)
	_nodSourcePath.text_submitted.connect(func(strPath: String) -> void: load_source(strPath))
	_nodSourceMap = _map_row(nodBox, _save_source_map)
	_nodSourceMap.resource_changed.connect(func(_resMap: Resource) -> void: load_source(_nodSourcePath.text))
	_nodSourceInfo = _info_label(nodBox)
	_nodSourceInfo.text = "Pick an FBX (Mixamo \"without skin\" is fine) to see the animations inside."
	_nodSourceTree = _tree(["Keep", "Animation", "Clip name", "Type", "Length", "Bones"], 1)
	_nodSourceTree.item_selected.connect(func() -> void:
		var objItem := _nodSourceTree.get_selected()
		if objItem:
			_nodPreview.show_animation(_nodSourcePath.text, (objItem.get_metadata(1) as Dictionary).name))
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
	_nodTargetPath = _path_row(nodBox, "res://player/player.tscn", "target", "Open scene", _use_open_scene)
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
	_nodAssignedTree.select_mode = Tree.SELECT_MULTI
	_nodAssignedTree.multi_selected.connect(func(objItem: TreeItem, _intColumn: int, bolSelected: bool) -> void:
		if bolSelected:
			_nodPreview.show_animation(_nodTargetPath.text.strip_edges(), objItem.get_text(0)))
	nodSplit.add_child(_nodAssignedTree)
	_nodAssignTree = _tree(["Add", "Clip", "Type"], 1)
	_nodAssignTree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodSplit.add_child(_nodAssignTree)
	nodBox.add_child(_build_bake_options())
	var nodRow := HBoxContainer.new()
	nodBox.add_child(nodRow)
	var nodAssign := Button.new()
	nodAssign.text = "Assign ticked"
	nodAssign.pressed.connect(_assign_ticked)
	nodRow.add_child(nodAssign)
	var nodRemove := Button.new()
	nodRemove.text = "Remove selected..."
	nodRemove.tooltip_text = "Take the animations selected under \"On this rig\" off it (from its tagged library)."
	nodRemove.pressed.connect(_ask_remove_assigned)
	nodRow.add_child(nodRemove)
	_nodAssignStatus = _info_label(nodRow)
	_nodAssignStatus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return nodBox


## The optimizer / immutable tracks / compression settings used when
## assigning, folded up under a title that says what's on. They're stored
## in Project Settings > Animation Manager > Bake.
func _build_bake_options() -> Control:
	var nodFold := FoldableContainer.new()
	nodFold.folded = true
	nodFold.tooltip_text = "How baked animations are trimmed when assigned, like Godot's own animation import options.\nChanges apply the next time clips are assigned (assign again to update a rig)."
	var nodFlow := HFlowContainer.new()
	nodFold.add_child(nodFlow)
	_nodBakeFold = nodFold
	var nodOptimize := _bake_check(nodFlow, "Optimize", AnimationManagerSettings.KEY_OPTIMIZE,
			"Drop keys the motion doesn't need, within the errors next to it. Saves memory with no visible change at the default errors.")
	var nodVelocity := _bake_spin(nodFlow, "velocity err", AnimationManagerSettings.KEY_VELOCITY_ERROR, 0.0, 1.0, 0.001,
			"Max velocity error. Higher drops more keys (and can make motion less exact).")
	var nodAngular := _bake_spin(nodFlow, "angle err", AnimationManagerSettings.KEY_ANGULAR_ERROR, 0.0, 1.0, 0.001,
			"Max angular error. Higher drops more keys (and can make rotations less exact).")
	var nodPrecision := _bake_spin(nodFlow, "precision", AnimationManagerSettings.KEY_PRECISION_ERROR, 1.0, 6.0, 1.0,
			"Max precision error (decimal places compared). Lower drops more keys.")
	_bake_check(nodFlow, "Remove unchanged tracks", AnimationManagerSettings.KEY_REMOVE_IMMUTABLE,
			"Remove bone tracks that never move the bone from its rest pose (Godot's \"Remove Immutable Tracks\").")
	var nodCompress := _bake_check(nodFlow, "Compress", AnimationManagerSettings.KEY_COMPRESS,
			"Store the animations compressed: much smaller, slightly lossy, and no longer editable as keys.")
	var nodPage := _bake_spin(nodFlow, "page", AnimationManagerSettings.KEY_PAGE_SIZE, 4.0, 512.0, 1.0,
			"Compression page size in KB. Bigger pages compress long animations a little better.")
	nodPage.suffix = "KB"
	var cllSync := func() -> void:
		for nodSpin: SpinBox in [nodVelocity, nodAngular, nodPrecision]:
			nodSpin.editable = nodOptimize.button_pressed
		nodPage.editable = nodCompress.button_pressed
		_update_bake_title()
	nodOptimize.toggled.connect(func(_bolOn: bool) -> void: cllSync.call())
	nodCompress.toggled.connect(func(_bolOn: bool) -> void: cllSync.call())
	cllSync.call()
	return nodFold


func _bake_check(nodParent: Control, strText: String, strKey: String, strTooltip: String) -> CheckBox:
	var nodCheck := CheckBox.new()
	nodCheck.text = strText
	nodCheck.tooltip_text = strTooltip
	nodCheck.button_pressed = bool(ProjectSettings.get_setting(strKey, false))
	nodCheck.toggled.connect(func(bolOn: bool) -> void:
		AnimationManagerSettings.set_value(strKey, bolOn)
		_update_bake_title())
	nodParent.add_child(nodCheck)
	return nodCheck


func _bake_spin(nodParent: Control, strText: String, strKey: String, fltMin: float, fltMax: float, fltStep: float, strTooltip: String) -> SpinBox:
	var nodRow := HBoxContainer.new()
	nodRow.tooltip_text = strTooltip
	nodParent.add_child(nodRow)
	var nodLabel := Label.new()
	nodLabel.text = strText
	nodLabel.mouse_filter = Control.MOUSE_FILTER_PASS
	nodRow.add_child(nodLabel)
	var nodSpin := SpinBox.new()
	nodSpin.min_value = fltMin
	nodSpin.max_value = fltMax
	nodSpin.step = fltStep
	nodSpin.tooltip_text = strTooltip
	var bolWhole := is_equal_approx(fltStep, 1.0)
	nodSpin.value = float(ProjectSettings.get_setting(strKey, fltMin))
	nodSpin.value_changed.connect(func(fltValue: float) -> void:
		AnimationManagerSettings.set_value(strKey, roundi(fltValue) if bolWhole else fltValue)
		_update_bake_title())
	nodRow.add_child(nodSpin)
	return nodSpin


func _update_bake_title() -> void:
	if _nodBakeFold == null:
		return
	var dicOptions := AnimationManagerSettings.bake_options()
	var strOnArray := PackedStringArray()
	if dicOptions.optimize:
		strOnArray.append("optimize")
	if dicOptions.remove_immutable:
		strOnArray.append("remove unchanged tracks")
	if dicOptions.compress:
		strOnArray.append("compress (%d KB pages)" % dicOptions.page_size)
	_nodBakeFold.title = "Bake options: " + (", ".join(strOnArray) if not strOnArray.is_empty() else "none (full keys)")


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
		objItem.set_editable(0, true)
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


func _on_clip_selected(objItem: TreeItem, _intColumn: int, bolSelected: bool) -> void:
	if not bolSelected or not objItem.get_metadata(0) is HumanoidClip:
		return
	var resClip := objItem.get_metadata(0) as HumanoidClip
	EditorInterface.edit_resource(resClip)
	_nodPreview.show_clip(resClip)


func _on_hit_time_set(resClip: HumanoidClip, fltTime: float) -> void:
	resClip.fltHitTime = snappedf(fltTime, 0.001)
	ResourceSaver.save(resClip)
	EditorInterface.edit_resource(resClip)
	_nodClipStatus.text = "%s hits at %.2f s. Assign it again to update rigs that have it." % [resClip.strClipName, resClip.fltHitTime]
	refresh_clips()


func _selected_clips() -> Array[HumanoidClip]:
	var resOutArray: Array[HumanoidClip] = []
	var objItem := _nodClipTree.get_next_selected(null)
	while objItem:
		if objItem.get_metadata(0) is HumanoidClip:
			resOutArray.append(objItem.get_metadata(0))
		objItem = _nodClipTree.get_next_selected(objItem)
	return resOutArray


func _ask_delete_clips() -> void:
	var resClipArray := _selected_clips()
	if resClipArray.is_empty():
		_nodClipStatus.text = "Select the clips to delete first (Ctrl or Shift for several)."
		return
	var strNameArray := PackedStringArray()
	for resClip in resClipArray:
		strNameArray.append(resClip.strClipName)
	_confirm("Delete %d clip%s from the library?\n\n%s\n\nTheir files go to the system trash. Rigs they were assigned to keep their copies; remove those under \"On this rig\"." % [
			resClipArray.size(), "" if resClipArray.size() == 1 else "s", "\n".join(strNameArray)],
			_delete_clips.bind(resClipArray))


func _delete_clips(resClipArray: Array[HumanoidClip]) -> void:
	var strDoneArray := PackedStringArray()
	var strProblemArray := PackedStringArray()
	for resClip in resClipArray:
		var strName := resClip.strClipName
		var strError := ClipExtractor.delete_clip(resClip)
		if strError == "":
			strDoneArray.append(strName)
		else:
			strProblemArray.append(strError)
	_nodClipStatus.text = ("Deleted " + ", ".join(strDoneArray) + "." if not strDoneArray.is_empty() else "") \
			+ (" " + "; ".join(strProblemArray) if not strProblemArray.is_empty() else "")
	_nodPreview.clear()
	EditorInterface.inspect_object(null)
	EditorInterface.get_resource_filesystem().scan()
	refresh_clips()


func _confirm(strText: String, cllAction: Callable) -> void:
	_cllConfirmed = cllAction
	_nodConfirm.dialog_text = strText
	_nodConfirm.popup_centered()


func _on_clip_edited() -> void:
	var objItem := _nodClipTree.get_edited()
	var resClip := objItem.get_metadata(0) as HumanoidClip
	if resClip == null:
		return
	match _nodClipTree.get_edited_column():
		0:
			var strOld := resClip.strClipName
			var strError := ClipExtractor.rename_clip(resClip, objItem.get_text(0))
			if strError != "":
				_nodClipStatus.text = "Couldn't rename %s: %s." % [strOld, strError]
			elif strOld != resClip.strClipName:
				_nodClipStatus.text = "Renamed %s to %s (and its file). Rigs keep the old name until you assign it again." % [strOld, resClip.strClipName]
			EditorInterface.get_resource_filesystem().scan()
			refresh_clips.call_deferred()
			return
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
	_nodSourceInfo.text = "%d animations. Skeleton %s: %d of %d bones matched as humanoid%s. %s" % [
			dicAnimArray.size(), nodSkeleton.name, objRig.dicProfileToBone.size(), nodSkeleton.get_bone_count(),
			", scale x%s fixed" % snappedf(objRig.fltMetresPerUnit, 0.001) if not is_equal_approx(objRig.fltMetresPerUnit, 1.0) else "",
			_bones_advice(strMissingArray)]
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
		_nodTargetInfo.text = "Skeleton %s: %d of %d bones matched. %s %s" % [
				nodRoot.get_path_to(nodSkeleton), objRig.dicProfileToBone.size(), nodSkeleton.get_bone_count(),
				_bones_advice(strMissingArray),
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


func _ask_remove_assigned() -> void:
	var strNameArray := PackedStringArray()
	var objItem := _nodAssignedTree.get_next_selected(null)
	while objItem:
		strNameArray.append(objItem.get_text(0))
		objItem = _nodAssignedTree.get_next_selected(objItem)
	if strNameArray.is_empty():
		_nodAssignStatus.text = "Select animations under \"On this rig\" first (Ctrl or Shift for several)."
		return
	var strPath := _nodTargetPath.text.strip_edges()
	_confirm("Remove %d animation%s from %s?\n\n%s\n\nThe clips stay in the library, so you can assign them again." % [
			strNameArray.size(), "" if strNameArray.size() == 1 else "s", strPath.get_file(), "\n".join(strNameArray)],
			_remove_assigned.bind(strPath, strNameArray))


func _remove_assigned(strPath: String, strNameArray: PackedStringArray) -> void:
	var nodRoot := _target_root(strPath)
	if nodRoot == null:
		return
	var bolLive := nodRoot == EditorInterface.get_edited_scene_root()
	var strSkippedArray := PackedStringArray()
	var strRemovedArray := ClipBaker.remove_assigned(nodRoot, Array(strNameArray), strSkippedArray)
	var nodPlayer := ClipBaker.find_player(nodRoot)
	var bolEmbedded := nodPlayer != null and nodPlayer.has_animation_library(ClipBaker.LIBRARY_NAME) \
			and (nodPlayer.get_animation_library(ClipBaker.LIBRARY_NAME).resource_path == "" \
			or nodPlayer.get_animation_library(ClipBaker.LIBRARY_NAME).resource_path.contains("::"))
	if not strRemovedArray.is_empty() and bolEmbedded:
		# the library lives inside the scene file, so the scene needs saving
		if bolLive:
			EditorInterface.mark_scene_as_unsaved()
		else:
			var resPacked := PackedScene.new()
			resPacked.pack(nodRoot)
			ResourceSaver.save(resPacked, strPath)
	if not bolLive:
		nodRoot.free()
	_nodAssignStatus.text = ("Removed " + ", ".join(strRemovedArray) + "." if not strRemovedArray.is_empty() else "") \
			+ (" Left alone (not in the tagged library): " + ", ".join(strSkippedArray) if not strSkippedArray.is_empty() else "")
	_nodPreview.clear()
	EditorInterface.get_resource_filesystem().scan()
	load_target(strPath)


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
		_nodAssignStatus.text = "Added %s to %s%s%s." % [", ".join(dicReport.added), dicReport.library,
				" (%d unchanged tracks removed)" % dicReport.tracks_removed if dicReport.get("tracks_removed", 0) > 0 else "",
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


func _bones_advice(strMissingArray: PackedStringArray) -> String:
	if strMissingArray.is_empty():
		return "All main bones recognised, no bone map needed."
	return "Not recognised: %s. Use \"Make map\", set those bones in the Inspector, then pick the map." % ", ".join(strMissingArray)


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
