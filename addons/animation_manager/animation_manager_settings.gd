@tool
class_name AnimationManagerSettings
extends RefCounted
## The Animation Manager's settings, kept in Project Settings under
## "animation_manager/" so each project can use its own folders and clip
## types. The plugin adds them with these defaults when it is enabled.

const KEY_CLIPS_DIR := "animation_manager/folders/clips"
const KEY_BONE_MAPS_DIR := "animation_manager/folders/bone_maps"
const KEY_TYPES := "animation_manager/clips/types"
const DEFAULT_CLIPS_DIR := "res://animations/clips"
const DEFAULT_BONE_MAPS_DIR := "res://animations/bone_maps"
const DEFAULT_TYPES: Array[String] = ["idle", "walk", "run", "turn", "attack", "die", "other"]

## How animations are trimmed when clips are baked onto a rig (Assign).
## Same meaning as the Animation import options of the same names.
const KEY_OPTIMIZE := "animation_manager/bake/optimizer/enabled"
const KEY_VELOCITY_ERROR := "animation_manager/bake/optimizer/max_velocity_error"
const KEY_ANGULAR_ERROR := "animation_manager/bake/optimizer/max_angular_error"
const KEY_PRECISION_ERROR := "animation_manager/bake/optimizer/max_precision_error"
const KEY_REMOVE_IMMUTABLE := "animation_manager/bake/remove_immutable_tracks"
const KEY_COMPRESS := "animation_manager/bake/compression/enabled"
const KEY_PAGE_SIZE := "animation_manager/bake/compression/page_size"
const DEFAULT_OPTIMIZE := true
const DEFAULT_VELOCITY_ERROR := 0.01
const DEFAULT_ANGULAR_ERROR := 0.01
const DEFAULT_PRECISION_ERROR := 3
const DEFAULT_REMOVE_IMMUTABLE := true
const DEFAULT_COMPRESS := false
const DEFAULT_PAGE_SIZE := 8  # KB


static func register() -> void:
	_add(KEY_CLIPS_DIR, DEFAULT_CLIPS_DIR, TYPE_STRING, PROPERTY_HINT_DIR, "")
	_add(KEY_BONE_MAPS_DIR, DEFAULT_BONE_MAPS_DIR, TYPE_STRING, PROPERTY_HINT_DIR, "")
	_add(KEY_TYPES, PackedStringArray(DEFAULT_TYPES), TYPE_PACKED_STRING_ARRAY, PROPERTY_HINT_NONE, "")
	_add(KEY_OPTIMIZE, DEFAULT_OPTIMIZE, TYPE_BOOL, PROPERTY_HINT_NONE, "")
	_add(KEY_VELOCITY_ERROR, DEFAULT_VELOCITY_ERROR, TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,1,0.001")
	_add(KEY_ANGULAR_ERROR, DEFAULT_ANGULAR_ERROR, TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,1,0.001")
	_add(KEY_PRECISION_ERROR, DEFAULT_PRECISION_ERROR, TYPE_INT, PROPERTY_HINT_RANGE, "1,6,1")
	_add(KEY_REMOVE_IMMUTABLE, DEFAULT_REMOVE_IMMUTABLE, TYPE_BOOL, PROPERTY_HINT_NONE, "")
	_add(KEY_COMPRESS, DEFAULT_COMPRESS, TYPE_BOOL, PROPERTY_HINT_NONE, "")
	_add(KEY_PAGE_SIZE, DEFAULT_PAGE_SIZE, TYPE_INT, PROPERTY_HINT_RANGE, "4,512,1,suffix:KB")


## Where extracted clips are saved.
static func clips_dir() -> String:
	return String(ProjectSettings.get_setting(KEY_CLIPS_DIR, DEFAULT_CLIPS_DIR))


## Where "Make map" puts bone maps.
static func bone_maps_dir() -> String:
	return String(ProjectSettings.get_setting(KEY_BONE_MAPS_DIR, DEFAULT_BONE_MAPS_DIR))


## The clip types to tag with, in list order.
static func types() -> Array[String]:
	var strOutArray: Array[String] = []
	for strType in ProjectSettings.get_setting(KEY_TYPES, PackedStringArray(DEFAULT_TYPES)):
		strOutArray.append(String(strType))
	if strOutArray.is_empty():
		strOutArray.assign(DEFAULT_TYPES)
	return strOutArray


## The bake options as one Dictionary (keys: optimize, velocity_error,
## angular_error, precision_error, remove_immutable, compress, page_size),
## for ClipBaker.assign().
static func bake_options() -> Dictionary:
	return {
		"optimize": bool(ProjectSettings.get_setting(KEY_OPTIMIZE, DEFAULT_OPTIMIZE)),
		"velocity_error": float(ProjectSettings.get_setting(KEY_VELOCITY_ERROR, DEFAULT_VELOCITY_ERROR)),
		"angular_error": float(ProjectSettings.get_setting(KEY_ANGULAR_ERROR, DEFAULT_ANGULAR_ERROR)),
		"precision_error": int(ProjectSettings.get_setting(KEY_PRECISION_ERROR, DEFAULT_PRECISION_ERROR)),
		"remove_immutable": bool(ProjectSettings.get_setting(KEY_REMOVE_IMMUTABLE, DEFAULT_REMOVE_IMMUTABLE)),
		"compress": bool(ProjectSettings.get_setting(KEY_COMPRESS, DEFAULT_COMPRESS)),
		"page_size": int(ProjectSettings.get_setting(KEY_PAGE_SIZE, DEFAULT_PAGE_SIZE)),
	}


## Change one setting from the panel and save project.godot.
static func set_value(strKey: String, varValue: Variant) -> void:
	ProjectSettings.set_setting(strKey, varValue)
	ProjectSettings.save()


static func _add(strKey: String, varDefault: Variant, intType: int, intHint: int, strHint: String) -> void:
	if not ProjectSettings.has_setting(strKey):
		ProjectSettings.set_setting(strKey, varDefault)
	ProjectSettings.set_initial_value(strKey, varDefault)
	ProjectSettings.add_property_info({"name": strKey, "type": intType, "hint": intHint, "hint_string": strHint})
